import os
import sys
import io
import json
import random
import asyncio
import subprocess
import threading
import collections
import shutil
import psutil
import requests as req
from pathlib import Path
from datetime import datetime

from dotenv import load_dotenv
import uvicorn
from fastapi import FastAPI, Request, WebSocket, WebSocketDisconnect
from fastapi.responses import FileResponse, JSONResponse
from fastapi.middleware.cors import CORSMiddleware

# ------------------------------------------------------------------ #
# Config — load .env before any os.getenv() call
# ------------------------------------------------------------------ #
# Este módulo vive em backend/src/. Ao rodar `python backend/src/dashboard_server.py`,
# o Python já coloca backend/src no sys.path, então os módulos irmãos (cycle_metrics,
# prompt/, storage/, config/, chroma_key) são importáveis sem manipular sys.path.
SRC_DIR     = Path(__file__).resolve().parent
BACKEND_DIR = SRC_DIR.parent
load_dotenv(BACKEND_DIR / ".env")

COMFYUI_URL    = os.getenv("COMFYUI_URL",         "http://127.0.0.1:8188")
COMFYUI_BAT    = Path(os.getenv("COMFYUI_BAT_PATH",    r"D:\Projetos\PhaseGen\ComfyUI\run.bat"))
COMFYUI_OUTPUT = Path(os.getenv("COMFYUI_OUTPUT_PATH", r"D:\Projetos\PhaseGen\ComfyUI\ComfyUI\output"))
COMFYUI_INPUT  = Path(os.getenv("COMFYUI_INPUT_PATH",  r"D:\Projetos\PhaseGen\ComfyUI\ComfyUI\input"))
LOGS_DIR             = BACKEND_DIR / "generation_logs"
CHROMA_CONFIG_PATH   = SRC_DIR / "config" / "chroma_config.json"
DASHBOARD_HTML       = SRC_DIR / "static" / "dashboard.html"
WORKFLOWS_DIR        = BACKEND_DIR / "workflows" / "api"
WORKFLOWS_INPUTS_DIR = BACKEND_DIR / "workflows" / "inputs"

import cycle_metrics as _cm
import metrics_writer as _mw


# ------------------------------------------------------------------ #
# Chroma key config helpers
# ------------------------------------------------------------------ #
_CHROMA_DEFAULTS = {
    "reference":    30.0,
    "middle":       30.0,
    "intermediary": 30.0,
    "spritesheet":  30.0,
    "removal_target": {
        "reference":    {"min": 86.5,  "max": 87.75},
        "middle":       {"min": None,  "max": None},
        "intermediary": {"min": None,  "max": None},
        "spritesheet":  {"min": None,  "max": None},
    },
    "enabled": {
        "reference":    True,
        "spritesheet":  True,
        "middle":       True,
        "intermediary": True,
    },
    "per_reference": {},
}


def _load_chroma_config() -> dict:
    # Start from a deep copy of defaults (json round-trip avoids reference aliasing).
    cfg = json.loads(json.dumps(_CHROMA_DEFAULTS))
    if CHROMA_CONFIG_PATH.exists():
        try:
            with open(CHROMA_CONFIG_PATH, "r", encoding="utf-8") as fh:
                saved = json.load(fh)
            for k in ("reference", "middle", "intermediary", "spritesheet"):
                if k in saved:
                    cfg[k] = saved[k]
            for layer, bounds in (saved.get("removal_target") or {}).items():
                if layer in cfg["removal_target"] and isinstance(bounds, dict):
                    cfg["removal_target"][layer] = {
                        "min": bounds.get("min"),
                        "max": bounds.get("max"),
                    }
            for layer, flag in (saved.get("enabled") or {}).items():
                if layer in cfg["enabled"]:
                    cfg["enabled"][layer] = bool(flag)
            for name, entry in (saved.get("per_reference") or {}).items():
                if not isinstance(entry, dict):
                    continue
                rt = entry.get("removal_target") or {}
                sp = entry.get("sample_points") or []
                cfg["per_reference"][name] = {
                    "threshold": entry.get("threshold"),
                    "removal_target": {"min": rt.get("min"), "max": rt.get("max")},
                    "sample_points": [
                        [int(p[0]), int(p[1])]
                        for p in sp
                        if isinstance(p, (list, tuple)) and len(p) == 2
                    ],
                }
        except (json.JSONDecodeError, OSError, KeyError, TypeError, ValueError) as e:
            sys.__stdout__.write(f"[ChromaConfig] Aviso: falha ao ler chroma config ({e}), usando padrões\n")
    return cfg


def _save_chroma_config(cfg: dict):
    CHROMA_CONFIG_PATH.parent.mkdir(parents=True, exist_ok=True)
    tmp = CHROMA_CONFIG_PATH.with_suffix(".tmp")
    with open(tmp, "w", encoding="utf-8") as fh:
        json.dump(cfg, fh, indent=2)
    tmp.replace(CHROMA_CONFIG_PATH)  # atomic on POSIX; near-atomic on Windows


def _apply_chroma_key_on_copy(
    src_path: str,
    sample_points,
    threshold: float,
    target_min: "float | None" = None,
    target_max: "float | None" = None,
    layer_name: str = "",
) -> str:
    """
    Copy src_path to a sibling temp file (<stem>_ck.png), apply chroma key
    (with optional auto-threshold adjustment) on that copy, and return the
    copy's path.  The original file at src_path is never modified.
    Caller is responsible for deleting the returned path when done.
    """
    from chroma_key import apply_chroma_key_auto
    src = Path(src_path)
    tmp = str(src.with_stem(src.stem + "_ck").with_suffix(".png"))
    shutil.copy2(src_path, tmp)
    out_path, _, _ = apply_chroma_key_auto(
        tmp, sample_points, threshold,
        target_min=target_min, target_max=target_max,
        layer_name=layer_name,
    )
    return out_path


# ------------------------------------------------------------------ #
# Workflow audit
# ------------------------------------------------------------------ #
def _audit_workflows():
    """
    Read all workflow JSONs and report broken node references, missing input
    files, and node IDs expected by the pipeline but absent in the workflow.
    Prints results to terminal — does NOT auto-fix anything.
    """
    import re

    # Node IDs the pipeline code reads from each background workflow.
    # Source of truth: comfyui_client.py constants _BG_NODE_*.
    _EXPECTED: dict[str, list[str]] = {
        "api_far_layer.json":          ["230", "228", "225", "211"],
        "api_middle_layer.json":       ["230", "228", "236", "225", "211"],
        "api_intermediary_layer.json": ["230", "228", "236", "225", "211"],
        "api_near_layer.json":         ["230", "225", "211"],
    }

    _TEMP_PAT = re.compile(r"(ComfyUI_temp_|_\d{12,})")

    # Nodes whose LoadImage filenames are overwritten at runtime — skip file checks.
    _DYNAMIC_NODES: dict[str, set] = {
        "api_spritesheet.json": {"68"},  # reference frame copied by generate_spritesheet
    }

    def _exists_in_inputs(fname: str) -> bool:
        name = Path(fname).name
        return any(True for _ in WORKFLOWS_INPUTS_DIR.rglob(name))

    workflow_files = [
        "api_far_layer.json",
        "api_middle_layer.json",
        "api_intermediary_layer.json",
        "api_near_layer.json",
        "api_reference_frame.json",
        "api_spritesheet.json",
    ]

    total_issues = 0
    lines: list[str] = []

    for fname in workflow_files:
        fpath = WORKFLOWS_DIR / fname
        file_issues: list[str] = []

        if not fpath.exists():
            lines.append(f"  [{fname}] ARQUIVO NÃO ENCONTRADO")
            total_issues += 1
            continue

        try:
            with open(fpath, "r", encoding="utf-8") as fh:
                wf: dict = json.load(fh)
        except (json.JSONDecodeError, OSError) as e:
            lines.append(f"  [{fname}] ERRO DE JSON: {e}")
            total_issues += 1
            continue

        # 1. Internal node references
        for nid, node in wf.items():
            for key, val in node.get("inputs", {}).items():
                if isinstance(val, list) and len(val) == 2 and isinstance(val[0], (str, int)):
                    ref = str(val[0])
                    if ref not in wf:
                        file_issues.append(
                            f"    Nó {nid} entrada '{key}' referencia nó {ref} inexistente"
                        )

        # 2. LoadImage file existence
        dynamic_skip = _DYNAMIC_NODES.get(fname, set())
        for nid, node in wf.items():
            if node.get("class_type") == "LoadImage":
                if nid in dynamic_skip:
                    continue
                img = node.get("inputs", {}).get("image", "")
                if not img:
                    continue
                if _TEMP_PAT.search(img):
                    file_issues.append(
                        f"    Nó {nid} LoadImage '{img}' parece arquivo temporário (não estará em workflows/inputs)"
                    )
                elif not _exists_in_inputs(img):
                    file_issues.append(
                        f"    Nó {nid} LoadImage '{img}' não encontrado em workflows/inputs"
                    )

        # 3. Pipeline-expected node presence (bg workflows only)
        if fname in _EXPECTED:
            for exp_nid in _EXPECTED[fname]:
                if exp_nid not in wf:
                    file_issues.append(
                        f"    Nó '{exp_nid}' esperado pelo pipeline (comfyui_client.py) está AUSENTE"
                    )

        if file_issues:
            total_issues += len(file_issues)
            lines.append(f"  [{fname}] {len(file_issues)} problema(s):")
            lines.extend(file_issues)

    print("\n[Workflow Audit] " + "─" * 55)
    if total_issues == 0:
        print("[Workflow Audit] Sem problemas detectados.")
    else:
        print(f"[Workflow Audit] {total_issues} problema(s) encontrado(s) — verifique antes da próxima geração:\n")
        for ln in lines:
            print(ln)
    print("[Workflow Audit] " + "─" * 55 + "\n")

_session_log_file: Path | None = None
_stop_requested:   bool       = False


def _new_session_log() -> Path:
    global _session_log_file
    LOGS_DIR.mkdir(parents=True, exist_ok=True)
    ts = datetime.now().strftime("%Y-%m-%d_%H-%M-%S")
    _session_log_file = LOGS_DIR / f"session_{ts}.log"
    return _session_log_file


ASSET_PREFIXES = {
    "ReferenceFrame": "reference",
    "Spritesheet":    "spritesheet",
    "FarLayer":       "far",
    "MiddleLayer":    "mid",
    "NearLayer":      "near",
}

app = FastAPI()
app.add_middleware(CORSMiddleware, allow_origins=["*"], allow_methods=["*"], allow_headers=["*"])

# ------------------------------------------------------------------ #
# Estado global
# ------------------------------------------------------------------ #
log_buffer: collections.deque = collections.deque(maxlen=500)
ws_clients:      list[WebSocket] = []
generation_task                  = None
cycle_interval_seconds: int      = 60   # configurable via /api/cycle-interval

stats = {
    "total_cycles":     0,
    "total_assets":     0,
    "last_cycle_secs":  None,
    "provider_counts":  {"GroqProvider": 0, "GeminiProvider": 0, "OpenRouterProvider": 0},
    "cycle_start":      None,
}

current_info = {
    "step":        None,
    "step_index":  0,
    "step_total":  4,
    "biome":       None,
    "enemy":       None,
    "provider":    None,
    "cycle":       0,
}


class _ThreadFilteredStream(io.TextIOBase):
    """
    Replaces sys.stdout. Prints from executor threads (pipeline code) are
    forwarded to the WebSocket log and persisted to LOG_FILE. Prints from
    the main thread pass through unchanged so log() doesn't double-broadcast.
    """
    def __init__(self, real_out, loop: asyncio.AbstractEventLoop):
        self._out  = real_out
        self._loop = loop
        self._main = threading.main_thread().ident
        self._buf: dict[int, str] = {}

    def write(self, text: str) -> int:
        if not text:
            return 0
        if threading.get_ident() == self._main:
            return self._out.write(text)
        tid = threading.get_ident()
        self._buf.setdefault(tid, "")
        self._buf[tid] += text
        while "\n" in self._buf[tid]:
            line, self._buf[tid] = self._buf[tid].split("\n", 1)
            if line.strip():
                self._out.write(line + "\n")
                self._out.flush()
                self._dispatch(line.strip())
        return len(text)

    def flush(self):
        self._out.flush()

    def _dispatch(self, line: str):
        ts    = datetime.now().strftime("%H:%M:%S")
        entry = f"[{ts}] {line}"
        log_buffer.append(entry)
        _write_log_file(entry)
        asyncio.run_coroutine_threadsafe(
            broadcast({"type": "log", "msg": entry, "level": _detect_level(line)}),
            self._loop,
        )

    @property
    def encoding(self):
        return getattr(self._out, "encoding", "utf-8")

    @property
    def errors(self):
        return getattr(self._out, "errors", "strict")

    def readable(self):  return False
    def writable(self):  return True
    def seekable(self):  return False


def _detect_level(text: str) -> str:
    t = text.upper()
    # Check warn first — an explicit "Aviso:" prefix must win even if the
    # attached exception message contains words like "Error" or "Exception".
    if any(w in t for w in ("WARN", "AVISO", "ENCERR")):
        return "warn"
    if any(w in t for w in ("ERRO", "ERROR", "FALHA", "EXCEPTION", "TRACEBACK", "ROLLBACK")):
        return "err"
    if any(w in t for w in ("CONCLUÍDO", "SALVO", "CRIADO", "UPLOAD", "TODOS OS")):
        return "ok"
    return "info"


def _write_log_file(entry: str):
    if _session_log_file is None:
        return
    try:
        with open(_session_log_file, "a", encoding="utf-8") as fh:
            fh.write(entry + "\n")
    except OSError as e:
        # Cannot route through log() here (that would recurse); write directly to stderr.
        sys.__stdout__.write(f"[log write error] {e}\n")


def log(msg: str, level: str = "info"):
    ts    = datetime.now().strftime("%H:%M:%S")
    entry = f"[{ts}] {msg}"
    log_buffer.append(entry)
    _write_log_file(entry)
    asyncio.create_task(broadcast({"type": "log", "msg": entry, "level": level}))
    sys.__stdout__.write(entry + "\n")
    sys.__stdout__.flush()


async def broadcast(data: dict):
    dead = []
    for ws in ws_clients:
        try:
            await ws.send_json(data)
        except Exception as e:
            sys.__stdout__.write(f"[WS] Client disconnected during broadcast: {e}\n")
            dead.append(ws)
    for ws in dead:
        if ws in ws_clients:
            ws_clients.remove(ws)


@app.on_event("startup")
async def _install_stdout():
    loop = asyncio.get_running_loop()
    sys.stdout = _ThreadFilteredStream(sys.__stdout__, loop)


async def _set_step(index: int, label: str):
    current_info["step"]       = label
    current_info["step_index"] = index
    log(label)
    await broadcast({
        "type":  "step",
        "index": index,
        "total": 4,
        "label": label,
    })


# ------------------------------------------------------------------ #
# Rotas — sistema
# ------------------------------------------------------------------ #
@app.get("/")
async def serve_dashboard():
    return FileResponse(DASHBOARD_HTML)


@app.get("/api/status")
async def status():
    comfyui_online = False
    try:
        r = req.get(f"{COMFYUI_URL}/system_stats", timeout=2)
        comfyui_online = r.status_code == 200
    except (req.exceptions.ConnectionError, req.exceptions.Timeout):
        pass

    return {
        "comfyui":        comfyui_online,
        "generating":     generation_task is not None and not generation_task.done(),
        "stop_requested": _stop_requested,
        "stats":          stats,
        "current":        current_info,
    }


@app.get("/api/llm-status")
async def llm_status():
    def _check():
        results = {}
        checks = {
            "Groq": {
                "url": "https://api.groq.com/openai/v1/models",
                "headers": {"Authorization": f"Bearer {os.getenv('GROQ_API_KEY', '')}"},
                "has_key": bool(os.getenv("GROQ_API_KEY")),
            },
            "Gemini": {
                "url": "https://generativelanguage.googleapis.com/v1beta/models",
                "headers": {"x-goog-api-key": os.getenv("GEMINI_API_KEY", "")},
                "has_key": bool(os.getenv("GEMINI_API_KEY")),
            },
            "OpenRouter": {
                "url": "https://openrouter.ai/api/v1/models",
                "headers": {"Authorization": f"Bearer {os.getenv('OPENROUTER_API_KEY', '')}"},
                "has_key": bool(os.getenv("OPENROUTER_API_KEY")),
            },
        }
        for name, cfg in checks.items():
            if not cfg["has_key"]:
                results[name] = "no_key"
                continue
            try:
                r = req.get(cfg["url"], headers=cfg["headers"], timeout=5)
                results[name] = "online" if r.status_code == 200 else "error"
            except req.exceptions.ConnectionError:
                results[name] = "offline"
            except (req.exceptions.Timeout, req.exceptions.RequestException):
                results[name] = "error"
        return results

    loop = asyncio.get_running_loop()
    results = await loop.run_in_executor(None, _check)
    return results


@app.get("/api/supabase-status")
async def supabase_status():
    url = os.getenv("SUPABASE_URL", "")
    key = os.getenv("SUPABASE_SERVICE_KEY", "")
    if not url or not key:
        return {"status": "no_key", "sprites": None, "phases": None, "backgrounds": None}

    def _count_table(table: str) -> "str | None":
        """Return the row count for a Supabase table, or None on failure."""
        try:
            r = req.get(
                f"{url}/rest/v1/{table}?select=count",
                headers={"apikey": key, "Authorization": f"Bearer {key}", "Prefer": "count=exact"},
                timeout=4,
            )
            return r.headers.get("content-range", "?").split("/")[-1]
        except req.exceptions.RequestException:
            return None

    def _check():
        try:
            r = req.get(
                f"{url}/rest/v1/",
                headers={"apikey": key, "Authorization": f"Bearer {key}"},
                timeout=4,
            )
            return {
                "status":      "online" if r.status_code < 400 else "error",
                "sprites":     _count_table("sprites"),
                "phases":      _count_table("phases"),
                "backgrounds": _count_table("background_layers"),
            }
        except req.exceptions.RequestException:
            return {"status": "offline", "sprites": None, "phases": None, "backgrounds": None}

    loop = asyncio.get_running_loop()
    return await loop.run_in_executor(None, _check)


@app.get("/api/logs")
async def get_logs():
    return JSONResponse(list(log_buffer)[-200:])


@app.get("/api/logs/history")
async def logs_history(limit: int = 500):
    if _session_log_file is None or not _session_log_file.exists():
        return JSONResponse([])
    def _read():
        try:
            with open(_session_log_file, "r", encoding="utf-8", errors="replace") as fh:
                lines = fh.readlines()
            return [ln.rstrip("\n") for ln in lines[-limit:] if ln.strip()]
        except OSError:
            return []
    loop = asyncio.get_running_loop()
    lines = await loop.run_in_executor(None, _read)
    return JSONResponse(lines)


@app.get("/api/logs/sessions")
async def list_sessions():
    """Return a list of all session log files, newest first."""
    if not LOGS_DIR.exists():
        return JSONResponse([])
    files = sorted(
        [f for f in LOGS_DIR.glob("session_*.log") if f.is_file()],
        key=lambda x: x.stat().st_mtime, reverse=True
    )[:100]
    return JSONResponse([
        {"name": f.name, "mtime": f.stat().st_mtime, "size": f.stat().st_size}
        for f in files
    ])


@app.get("/api/logs/session/{filename}")
async def get_session_log(filename: str):
    """Return the full content of a specific session log file."""
    safe_name = Path(filename).name
    if safe_name != filename or ".." in filename:
        return JSONResponse({"error": "invalid filename"}, status_code=400)
    path = LOGS_DIR / safe_name
    try:
        path.resolve().relative_to(LOGS_DIR.resolve())
    except ValueError:
        return JSONResponse({"error": "invalid filename"}, status_code=400)
    if not path.exists():
        return JSONResponse({"error": "not found"}, status_code=404)
    def _read():
        try:
            with open(path, "r", encoding="utf-8", errors="replace") as fh:
                lines = fh.readlines()
            return [ln.rstrip("\n") for ln in lines if ln.strip()]
        except OSError:
            return []
    loop = asyncio.get_running_loop()
    lines = await loop.run_in_executor(None, _read)
    return JSONResponse(lines)


@app.get("/api/supabase-breakdown")
async def supabase_breakdown():
    url = os.getenv("SUPABASE_URL", "")
    key = os.getenv("SUPABASE_SERVICE_KEY", "")
    if not url or not key:
        return JSONResponse({"error": "no_key"}, status_code=503)

    def _query():
        try:
            from storage.supabase_client import get_client
            client = get_client()
            phases  = client.table("phases").select("biome").execute().data
            enemies = client.table("enemy_types").select("body_type,movement_type").execute().data
            sprites = client.table("sprites").select("llm_provider").eq("type", "reference").execute().data

            def _count(rows, key):
                counts: dict = {}
                for row in rows:
                    v = row.get(key) or "unknown"
                    counts[v] = counts.get(v, 0) + 1
                return dict(sorted(counts.items(), key=lambda x: -x[1]))

            return {
                "total":        len(phases),
                "by_biome":     _count(phases,  "biome"),
                "by_body_type": _count(enemies, "body_type"),
                "by_movement":  _count(enemies, "movement_type"),
                "by_provider":  _count(sprites, "llm_provider"),
            }
        except Exception as e:  # Supabase SDK may raise its own exception types
            return {"error": str(e), "total": 0,
                    "by_biome": {}, "by_body_type": {}, "by_movement": {}, "by_provider": {}}

    loop = asyncio.get_running_loop()
    return await loop.run_in_executor(None, _query)


@app.get("/api/recent-assets")
async def recent_assets():
    assets = []
    if COMFYUI_OUTPUT.exists():
        files = sorted(
            [f for f in COMFYUI_OUTPUT.glob("*.png")],
            key=lambda x: x.stat().st_mtime, reverse=True
        )[:10]
        for f in files:
            asset_type = _classify_asset(f.name)
            if asset_type != "other":
                assets.append({
                    "name": f.name,
                    "url":  f"/api/asset/{f.name}",
                    "type": asset_type,
                    "mtime": f.stat().st_mtime,
                })
    return assets


@app.get("/api/asset/{filename}")
async def serve_asset(filename: str):
    # Reject names that contain path separators or attempt directory traversal.
    safe_name = Path(filename).name
    if safe_name != filename or ".." in filename:
        return JSONResponse({"error": "invalid filename"}, status_code=400)
    path = COMFYUI_OUTPUT / safe_name
    # Confirm the resolved path stays inside COMFYUI_OUTPUT.
    try:
        path.resolve().relative_to(COMFYUI_OUTPUT.resolve())
    except ValueError:
        return JSONResponse({"error": "invalid filename"}, status_code=400)
    if path.exists():
        return FileResponse(path)
    return JSONResponse({"error": "not found"}, status_code=404)


# ------------------------------------------------------------------ #
# Rotas — ComfyUI
# ------------------------------------------------------------------ #
@app.post("/api/comfyui/start")
async def start_comfyui():
    try:
        r = req.get(f"{COMFYUI_URL}/system_stats", timeout=2)
        if r.status_code == 200:
            return {"ok": True, "msg": "Já está rodando"}
    except (req.exceptions.ConnectionError, req.exceptions.Timeout):
        pass
    _launch_comfyui()
    log("ComfyUI iniciado", "ok")
    return {"ok": True, "msg": "Iniciando..."}


@app.post("/api/comfyui/stop")
async def stop_comfyui():
    killed = _kill_comfyui()
    msg = "Encerrado" if killed else "Processo não encontrado"
    log(f"ComfyUI: {msg}", "warn" if not killed else "ok")
    return {"ok": killed, "msg": msg}


# ------------------------------------------------------------------ #
# Rotas — Geração
# ------------------------------------------------------------------ #
@app.post("/api/generate/start")
async def start_generation():
    global generation_task
    if generation_task and not generation_task.done():
        return {"ok": False, "msg": "Geração já em andamento"}
    generation_task = asyncio.create_task(run_generation_loop())
    return {"ok": True, "msg": "Loop de geração iniciado"}


@app.post("/api/generate/stop")
async def stop_generation():
    global generation_task
    if generation_task and not generation_task.done():
        generation_task.cancel()
        log("Loop de geração encerrado pelo usuário", "warn")
        return {"ok": True, "msg": "Geração encerrada"}
    return {"ok": False, "msg": "Nenhuma geração em andamento"}


@app.get("/api/cycle-interval")
async def get_cycle_interval():
    return {"seconds": cycle_interval_seconds}


@app.post("/api/cycle-interval")
async def set_cycle_interval(request: Request):
    global cycle_interval_seconds
    body = await request.json()
    value = body.get("seconds")
    try:
        value = int(value)
        if value < 10:
            return JSONResponse({"ok": False, "error": "Mínimo de 10 segundos"}, status_code=400)
        cycle_interval_seconds = value
        log(f"Intervalo entre ciclos alterado para {value}s", "ok")
        await broadcast({"type": "cycle_interval", "seconds": value})
        return {"ok": True, "seconds": cycle_interval_seconds}
    except (TypeError, ValueError):
        return JSONResponse({"ok": False, "error": "Valor inválido"}, status_code=400)


@app.get("/api/metrics")
async def get_metrics():
    loop = asyncio.get_running_loop()
    data = await loop.run_in_executor(None, _mw.load)
    return JSONResponse(data)


@app.post("/api/metrics/reset")
async def reset_metrics_endpoint():
    loop = asyncio.get_running_loop()
    await loop.run_in_executor(None, _mw.reset_metrics)
    log("Métricas resetadas", "warn")
    await broadcast({"type": "metrics_updated"})
    return {"ok": True}


@app.get("/api/chroma-config")
async def get_chroma_config():
    loop = asyncio.get_running_loop()
    cfg  = await loop.run_in_executor(None, _load_chroma_config)
    return JSONResponse(cfg)


@app.post("/api/chroma-config")
async def save_chroma_config_route(request: Request):
    body = await request.json()

    def _pf(v):
        try:
            return float(v) if v is not None else None
        except (TypeError, ValueError):
            return None

    rt_body = body.get("removal_target") or {}
    removal_target = {}
    for _layer in ("reference", "middle", "intermediary", "spritesheet"):
        _lt = rt_body.get(_layer) or {}
        removal_target[_layer] = {"min": _pf(_lt.get("min")), "max": _pf(_lt.get("max"))}

    enabled_body = body.get("enabled") or {}
    enabled = {
        _layer: bool(enabled_body.get(_layer, True))
        for _layer in ("reference", "spritesheet", "middle", "intermediary")
    }

    loop     = asyncio.get_running_loop()
    existing = await loop.run_in_executor(None, _load_chroma_config)

    cfg = {
        "reference":    float(body.get("reference",    30.0)),
        "middle":       float(body.get("middle",       30.0)),
        "intermediary": float(body.get("intermediary", 30.0)),
        "spritesheet":  float(body.get("spritesheet",  30.0)),
        "removal_target": removal_target,
        "enabled": enabled,
        "per_reference": existing.get("per_reference", {}),
    }
    await loop.run_in_executor(None, _save_chroma_config, cfg)
    return {"ok": True}


def _scan_reference_images() -> dict:
    """
    List background-layer reference images (middle/intermediary depth maps)
    available for per-reference chroma key configuration. Scanned fresh on
    every call so new files dropped into workflows/inputs/ appear immediately.
    """
    result = {}
    for layer in ("middle", "intermediary"):
        d = WORKFLOWS_INPUTS_DIR / layer
        names = []
        if d.exists():
            for f in sorted(d.glob(f"{layer}_*_d.*")):
                if f.is_file():
                    names.append(f.stem)
        result[layer] = names
    return result


@app.get("/api/chroma-reference-scan")
async def chroma_reference_scan():
    from config.chroma_config import SAMPLE_POINTS as _sp
    loop = asyncio.get_running_loop()
    refs = await loop.run_in_executor(None, _scan_reference_images)
    return JSONResponse({
        **refs,
        "sample_points": {
            "middle":       _sp["middle"],
            "intermediary": _sp["intermediary"],
        },
    })


@app.post("/api/chroma-per-reference")
async def save_chroma_per_reference_route(request: Request):
    body = await request.json()

    def _pf(v):
        try:
            return float(v) if v is not None else None
        except (TypeError, ValueError):
            return None

    per_reference_body = body.get("per_reference") or {}
    per_reference = {}
    for name, entry in per_reference_body.items():
        if not isinstance(entry, dict):
            continue
        rt = entry.get("removal_target") or {}
        sp = entry.get("sample_points") or []
        points = []
        for p in sp:
            if isinstance(p, (list, tuple)) and len(p) == 2:
                try:
                    points.append([int(p[0]), int(p[1])])
                except (TypeError, ValueError):
                    return JSONResponse({"ok": False, "error": f"Pontos de amostra inválidos para '{name}'"}, status_code=400)
        per_reference[name] = {
            "threshold": float(entry.get("threshold", 30.0)),
            "removal_target": {"min": _pf(rt.get("min")), "max": _pf(rt.get("max"))},
            "sample_points": points,
        }

    loop     = asyncio.get_running_loop()
    existing = await loop.run_in_executor(None, _load_chroma_config)
    existing["per_reference"] = per_reference
    await loop.run_in_executor(None, _save_chroma_config, existing)
    return {"ok": True}


@app.post("/api/generate/schedule-stop")
async def schedule_stop():
    global _stop_requested
    if generation_task is None or generation_task.done():
        return {"ok": False, "scheduled": False, "msg": "Nenhuma geração em andamento"}
    _stop_requested = not _stop_requested
    active = _stop_requested
    msg = "Parada agendada — pipeline encerrará após este ciclo" if active else "Parada cancelada — continuando normalmente"
    log(msg, "warn" if active else "ok")
    await broadcast({"type": "stop_scheduled", "active": active})
    return {"ok": True, "scheduled": active}


# ------------------------------------------------------------------ #
# WebSocket
# ------------------------------------------------------------------ #
@app.websocket("/ws")
async def websocket_endpoint(websocket: WebSocket):
    await websocket.accept()
    ws_clients.append(websocket)
    try:
        await websocket.send_json({"type": "init", "logs": list(log_buffer)[-100:]})
        while True:
            await websocket.receive_text()
    except WebSocketDisconnect:
        if websocket in ws_clients:
            ws_clients.remove(websocket)


# ------------------------------------------------------------------ #
# Loop de geração
# ------------------------------------------------------------------ #
async def run_generation_loop():
    global _stop_requested
    _stop_requested = False  # always start fresh — don't inherit a stale flag
    _new_session_log()
    from prompt.builder import gerar_conceito, VALID_BIOMES
    from prompt.objective_builder import gerar_objetivo, gerar_intro_speech
    from comfyui_client import ComfyUIClient
    from storage.metadata_writer import save_full_phase
    from chroma_key import apply_chroma_key, composite_over_base
    from config.chroma_config import SAMPLE_POINTS as _CHROMA_SP

    # Run workflow audit before the first cycle so issues surface in the log.
    loop = asyncio.get_running_loop()
    await loop.run_in_executor(None, _audit_workflows)

    client = ComfyUIClient()
    cycle  = 0
    _ck_temps: list[str] = []  # temp chroma-key copies; reset each cycle

    try:
        while True:
            _ck_temps = []
            cycle += 1
            current_info["cycle"] = cycle
            stats["cycle_start"]  = datetime.now().isoformat()
            t_start = loop.time()
            _cm.reset()

            # Busca biomas recentes para evitar repetição
            def _get_recent_biomes():
                from storage.supabase_client import get_client
                result = get_client().table("phases") \
                    .select("biome") \
                    .order("created_at", desc=True) \
                    .limit(5) \
                    .execute()
                return [r["biome"] for r in result.data]

            try:
                biomas_recentes = await loop.run_in_executor(None, _get_recent_biomes)
            except Exception as e:
                log(f"Aviso: não foi possível buscar biomas recentes ({e}), escolhendo aleatoriamente", "warn")
                biomas_recentes = []

            # Escolhe bioma evitando repetição
            biomes_disponiveis = list(VALID_BIOMES - set(biomas_recentes))
            biome = random.choice(biomes_disponiveis) if biomes_disponiveis else random.choice(list(VALID_BIOMES))

            current_info["biome"]  = biome
            current_info["enemy"]  = None
            current_info["provider"] = None

            log(f"── Ciclo #{cycle} — bioma: {biome} ──", "ok")
            await broadcast({"type": "cycle_start", "cycle": cycle, "biome": biome})

            # ── Step 1: LLM concept generation ──────────────────────────
            await _set_step(1, "Geração de conceito via LLM")
            conceito = await loop.run_in_executor(None, gerar_conceito, biome)
            provider = conceito["provider"]
            enemy    = conceito["enemy"]
            prompts  = conceito["prompts"]

            current_info["enemy"]    = enemy["name"]
            current_info["provider"] = provider

            log(f"Conceito gerado via {provider} — inimigo: {enemy['name']}", "ok")
            stats["provider_counts"][provider] = \
                stats["provider_counts"].get(provider, 0) + 1

            # ── Chroma key config (loaded once per cycle) ───────────────────────
            chroma_cfg      = _load_chroma_config()
            _removal_target = chroma_cfg.get("removal_target", _CHROMA_DEFAULTS["removal_target"])
            _ck_enabled     = chroma_cfg.get("enabled", _CHROMA_DEFAULTS["enabled"])
            # snow uses base.png (magenta/special BG); all other biomes use base_w.jpg (white BG).
            _base_candidates = ("base.png", "base.jpg") if biome == "snow" else ("base_w.jpg", "base_w.png")
            _base_img: "str | None" = next(
                (str(WORKFLOWS_INPUTS_DIR / f) for f in _base_candidates
                 if (WORKFLOWS_INPUTS_DIR / f).exists()), None
            )

            # ── Step 2: ComfyUI character + objective + intro speech (parallel) ──
            await _set_step(2, "Geração de personagem (ComfyUI), objetivo e fala")
            char_gen_params = {
                "prompt":        prompts["npc"],
                "body_type":     enemy["body_type"],
                "movement_type": enemy["movement_type"],
                "biome":         biome,
            }

            _composited_ref: list[str] = []

            def _ref_transform(ref_path: str) -> str:
                if not _ck_enabled.get("reference", True):
                    print("[ChromaKey] Aviso: chroma key desabilitado para reference — usando imagem original")
                    if _base_img is None:
                        return ref_path
                    try:
                        comp = str(Path(ref_path).with_stem(Path(ref_path).stem + "_comp"))
                        composite_over_base(ref_path, _base_img, comp)
                        _composited_ref.append(comp)
                        return comp
                    except Exception as _ck_e:
                        print(f"[ChromaKey] Aviso: falha ao compor reference frame sobre base: {_ck_e}")
                        return ref_path

                _ref_tgt = _removal_target.get("reference", {})
                try:
                    ck_tmp = _apply_chroma_key_on_copy(
                        ref_path, _CHROMA_SP["reference"],
                        chroma_cfg.get("reference", 30.0),
                        target_min=_ref_tgt.get("min"),
                        target_max=_ref_tgt.get("max"),
                        layer_name="reference",
                    )
                    _composited_ref.append(ck_tmp)
                    if _base_img is None:
                        return ck_tmp
                    comp = str(Path(ck_tmp).with_stem(Path(ck_tmp).stem + "_comp"))
                    composite_over_base(ck_tmp, _base_img, comp)
                    _composited_ref.append(comp)
                    return comp
                except Exception as _ck_e:
                    print(f"[ChromaKey] Aviso: falha no chroma key do reference frame: {_ck_e}")
                    return ref_path

            def _gen_char() -> dict:
                try:
                    return client.generate_full_character(
                        char_gen_params, ref_transform=_ref_transform,
                    )
                finally:
                    for _p in _composited_ref:
                        try:
                            Path(_p).unlink(missing_ok=True)
                        except OSError:
                            pass

            resultado_char, objetivo, intro_speech = await asyncio.gather(
                loop.run_in_executor(None, _gen_char),
                loop.run_in_executor(None, gerar_objetivo, enemy),
                loop.run_in_executor(None, gerar_intro_speech, enemy),
            )
            log(f"Objetivo gerado: {objetivo['type']}", "ok")
            if intro_speech:
                log(f"Fala de introdução: {intro_speech[:60]}...", "ok")
            stats["total_assets"] += len(resultado_char["spritesheet"]) + len(resultado_char["reference"])
            log(f"Personagem gerado: {[Path(p).name for p in resultado_char['spritesheet']]}", "ok")

            # ── Chroma key: spritesheet ──────────────────────────────────────────
            if _ck_enabled.get("spritesheet", True):
                _sht_tgt = _removal_target.get("spritesheet", {})
                try:
                    _sheet_paths = list(resultado_char["spritesheet"])
                    _ck_sheet = await loop.run_in_executor(
                        None, _apply_chroma_key_on_copy,
                        _sheet_paths[0], _CHROMA_SP["spritesheet"],
                        chroma_cfg.get("spritesheet", 30.0),
                        _sht_tgt.get("min"), _sht_tgt.get("max"), "spritesheet",
                    )
                    _ck_temps.append(_ck_sheet)
                    _sheet_paths[0] = _ck_sheet
                    resultado_char = {**resultado_char, "spritesheet": _sheet_paths}
                    log(f"Chroma key aplicado: spritesheet — threshold={chroma_cfg.get('spritesheet', 30.0)}", "ok")
                except Exception as ck_err:
                    log(f"Aviso: falha no chroma key do spritesheet: {ck_err}", "warn")
            else:
                log("Chroma key desabilitado: spritesheet — usando imagem original", "warn")

            prompt_char = {
                "prompt":                prompts["npc"],
                "ref_negative_prompt":   resultado_char["ref_negative_prompt"],
                "sheet_negative_prompt": resultado_char["sheet_negative_prompt"],
                "ref_seed":              resultado_char["ref_seed"],
                "sheet_seed":            resultado_char["sheet_seed"],
                "provider":              provider,
                "body_type":             enemy["body_type"],
                "movement_type":         enemy["movement_type"],
            }

            # ── Step 3: ComfyUI background ───────────────────────────────
            await _set_step(3, "Geração de background (ComfyUI)")
            bg_gen_prompts = {
                "far":          {"prompt": prompts["far_layer"]},
                "mid":          {"prompt": prompts["middle_layer"]},
                "intermediary": {"prompt": prompts["intermediary_layer"]},
                "near":         {"prompt": prompts["near_layer"]},
            }
            resultado_bg = await loop.run_in_executor(
                None, client.generate_full_background, bg_gen_prompts, biome
            )
            stats["total_assets"] += 4
            log("Background gerado: far, mid, intermediary, near", "ok")

            prompts_bg = {
                "far":          {"prompt": prompts["far_layer"],          "negative_prompt": resultado_bg["far_negative_prompt"],   "seed": resultado_bg["far_seed"],   "provider": provider},
                "mid":          {"prompt": prompts["middle_layer"],        "negative_prompt": resultado_bg["mid_negative_prompt"],   "seed": resultado_bg["mid_seed"],   "provider": provider},
                "intermediary": {"prompt": prompts["intermediary_layer"],  "negative_prompt": resultado_bg["inter_negative_prompt"], "seed": resultado_bg["inter_seed"], "provider": provider},
                "near":         {"prompt": prompts["near_layer"],          "negative_prompt": resultado_bg["near_negative_prompt"],  "seed": resultado_bg["near_seed"],  "provider": provider},
            }

            bg_paths = {
                "far":          resultado_bg["far"][0],
                "mid":          resultado_bg["mid"][0],
                "intermediary": resultado_bg["intermediary"][0],
                "near":         resultado_bg["near"][0],
            }

            # ── Chroma key: background layers ───────────────────────────────────
            _per_reference = chroma_cfg.get("per_reference", {})
            _bg_ref_files = {
                "middle":       resultado_bg.get("mid_ref_file"),
                "intermediary": resultado_bg.get("inter_ref_file"),
            }
            for _lk, _ln in [("mid", "middle"), ("intermediary", "intermediary")]:
                if not _ck_enabled.get(_ln, True):
                    log(f"Chroma key desabilitado: {_ln} — usando imagem original", "warn")
                    continue

                _ref_file = _bg_ref_files.get(_ln)
                _per_ref  = _per_reference.get(_ref_file) if _ref_file else None
                if _per_ref:
                    _threshold = _per_ref.get("threshold")
                    if _threshold is None:
                        _threshold = chroma_cfg.get(_ln, 30.0)
                    _pr_tgt        = _per_ref.get("removal_target") or {}
                    _tgt_min       = _pr_tgt.get("min")
                    _tgt_max       = _pr_tgt.get("max")
                    _sample_points = _per_ref.get("sample_points") or _CHROMA_SP[_ln]
                    log(f"Chroma key: {_ln} — configuração por referência '{_ref_file}'", "info")
                else:
                    _bg_tgt        = _removal_target.get(_ln, {})
                    _threshold     = chroma_cfg.get(_ln, 30.0)
                    _tgt_min       = _bg_tgt.get("min")
                    _tgt_max       = _bg_tgt.get("max")
                    _sample_points = _CHROMA_SP[_ln]
                    log(f"Chroma key: {_ln} — configuração global (fallback, referência '{_ref_file}')", "info")

                try:
                    _ck_bg = await loop.run_in_executor(
                        None, _apply_chroma_key_on_copy,
                        bg_paths[_lk], _sample_points,
                        _threshold, _tgt_min, _tgt_max, _ln,
                    )
                    _ck_temps.append(_ck_bg)
                    bg_paths[_lk] = _ck_bg
                    log(f"Chroma key aplicado: {_lk} — threshold={_threshold}", "ok")
                except Exception as ck_err:
                    log(f"Aviso: falha no chroma key para '{_lk}': {ck_err}", "warn")

            # ── Step 4: Save to Supabase (1 automatic retry on transient error) ──
            await _set_step(4, "Salvando fase no Supabase")
            phase_id = None
            for _attempt in range(2):
                try:
                    phase_id = await loop.run_in_executor(
                        None, save_full_phase,
                        biome, enemy,
                        resultado_char["reference"][0],
                        resultado_char["spritesheet"][0],
                        prompt_char, bg_paths, prompts_bg, objetivo, intro_speech,
                    )
                    break
                except Exception as save_err:
                    if _attempt == 0:
                        log(f"Aviso: falha ao salvar fase, tentando novamente em 15s... ({save_err})", "warn")
                        _cm.record_retry()
                        await asyncio.sleep(15)
                    else:
                        raise
            log(f"Fase salva: {phase_id}", "ok")

            # ── Cycle done ───────────────────────────────────────────────
            elapsed = loop.time() - t_start
            stats["total_cycles"]    += 1
            stats["last_cycle_secs"]  = round(elapsed)

            current_info["step"]       = None
            current_info["step_index"] = 0

            snap = _cm.snapshot()
            await loop.run_in_executor(
                None, _mw.record_cycle,
                biome, enemy.get("body_type", ""),
                elapsed, snap["events"], snap["retries"],
            )

            log(f"── Ciclo #{cycle} ({biome}) concluído em {round(elapsed)}s ──", "ok")
            await broadcast({
                "type":     "cycle_done",
                "cycle":    cycle,
                "biome":    biome,
                "enemy":    enemy["name"],
                "provider": provider,
                "phase_id": phase_id,
                "elapsed":  round(elapsed),
                "stats":    stats,
            })
            await broadcast({"type": "metrics_updated"})

            # ── Clean up chroma-key temp copies ─────────────────────────────
            for _tmp in _ck_temps:
                try:
                    Path(_tmp).unlink(missing_ok=True)
                except OSError:
                    pass
            _ck_temps = []

            # ── Graceful stop check — only ever evaluated between cycles ────
            if _stop_requested:
                _stop_requested = False
                log("Parada agendada detectada — encerrando pipeline de forma limpa", "warn")
                await loop.run_in_executor(None, _cleanup_comfyui_inputs)
                _write_log_file(
                    f"[{datetime.now().strftime('%H:%M:%S')}] --- Sessão encerrada (parada agendada) ---"
                )
                await broadcast({"type": "stop_scheduled", "active": False})
                current_info["step"]       = None
                current_info["step_index"] = 0
                return

            log(f"Aguardando próximo ciclo ({cycle_interval_seconds}s)...")
            await asyncio.sleep(cycle_interval_seconds)

    except asyncio.CancelledError:
        current_info["step"]       = None
        current_info["step_index"] = 0
        for _tmp in _ck_temps:
            try:
                Path(_tmp).unlink(missing_ok=True)
            except OSError:
                pass
        log("Loop encerrado", "warn")
        _write_log_file(f"[{datetime.now().strftime('%H:%M:%S')}] --- Sessão encerrada ---")
    except Exception as e:
        current_info["step"]       = None
        current_info["step_index"] = 0
        for _tmp in _ck_temps:
            try:
                Path(_tmp).unlink(missing_ok=True)
            except OSError:
                pass
        log(f"Aviso: erro no pipeline, reiniciando em 30s... ({e})", "warn")
        _write_log_file(f"[{datetime.now().strftime('%H:%M:%S')}] --- Sessão encerrada com erro ---")
        await broadcast({"type": "error", "msg": str(e)})
        await asyncio.sleep(30)
        if generation_task and not generation_task.done():
            return  # already cancelled externally
        log("Reiniciando loop de geração...", "warn")
        asyncio.create_task(run_generation_loop())


# ------------------------------------------------------------------ #
# Helpers
# ------------------------------------------------------------------ #
def _cleanup_comfyui_inputs():
    """Remove any lingering workflow input files left in ComfyUI/input between cycles."""
    patterns = [
        "*-op.png", "*_op.png",
        "*-d.png",  "*_d.png",
        "*-latent.png", "*_latent.png",
        "*_n.png",
        "ReferenceFrame*.png",
    ]
    removed = []
    for pat in patterns:
        for f in COMFYUI_INPUT.glob(pat):
            try:
                f.unlink()
                removed.append(f.name)
            except OSError as e:
                print(f"[Pipeline] Aviso: falha ao remover {f.name}: {e}")
    if removed:
        print(f"[Pipeline] Limpeza: {len(removed)} arquivo(s) removidos de ComfyUI/input: {removed}")
    else:
        print("[Pipeline] Limpeza: nenhum arquivo temporário encontrado em ComfyUI/input")


def _launch_comfyui():
    subprocess.Popen(
        str(COMFYUI_BAT),
        cwd=str(COMFYUI_BAT.parent),
        shell=True,
        creationflags=subprocess.CREATE_NEW_CONSOLE,
    )


def _kill_comfyui() -> bool:
    for proc in psutil.process_iter(['pid', 'cmdline']):
        try:
            cmdline = proc.info.get('cmdline') or []
            if any('main.py' in c for c in cmdline) and any('ComfyUI' in c for c in cmdline):
                proc.kill()
                return True
        except (psutil.NoSuchProcess, psutil.AccessDenied):
            continue
    return False


def _classify_asset(name: str) -> str:
    for prefix, asset_type in ASSET_PREFIXES.items():
        if name.startswith(prefix):
            return asset_type
    return "other"


# ------------------------------------------------------------------ #
# Entry point
# ------------------------------------------------------------------ #
if __name__ == "__main__":
    print("Dashboard: http://localhost:5000")
    uvicorn.run(app, host="127.0.0.1", port=5000, log_level="warning")
