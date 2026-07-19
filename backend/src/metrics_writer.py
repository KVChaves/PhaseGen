"""
Persistent metrics storage.

Writes to backend/metrics/metrics.json using an atomic rename so a
concurrent write or crash never produces a corrupted file.

All public functions are non-blocking: exceptions are caught and logged
so a metrics write failure never interrupts the generation pipeline.
"""
import copy
import json
import threading
from pathlib import Path

METRICS_DIR  = Path(__file__).parent.parent / "metrics"
METRICS_FILE = METRICS_DIR / "metrics.json"

_lock = threading.Lock()

_BIOMES     = [
    "snow", "desert", "forest", "jungle", "swamp", "cave", "crystal",
    "volcanic", "graveyard", "ruins", "mechanical", "corrupted",
]
_BODY_TYPES = ["heavy", "light", "balanced"]
_PROVIDERS  = ["groq", "gemini", "openrouter"]

_BLANK: dict = {
    "total_cycles":                0,
    "avg_generation_time_seconds": 0.0,
    "body_type_distribution":      {bt: 0 for bt in _BODY_TYPES},
    "biome_distribution":          {b:  0 for b  in _BIOMES},
    "provider_stats": {
        p: {"success": 0, "failure": 0} for p in _PROVIDERS
    },
    "total_retries": 0,
}


# ------------------------------------------------------------------ #
# Internal helpers
# ------------------------------------------------------------------ #

def _blank() -> dict:
    return copy.deepcopy(_BLANK)


def _normalize(raw: str) -> str:
    """'GroqProvider' → 'groq', 'GeminiProvider' → 'gemini', etc."""
    return raw.lower().replace("provider", "").strip()


def _backfill(data: dict) -> None:
    for key, val in _BLANK.items():
        if key not in data:
            data[key] = copy.deepcopy(val)
    for bt in _BODY_TYPES:
        data["body_type_distribution"].setdefault(bt, 0)
    for b in _BIOMES:
        data["biome_distribution"].setdefault(b, 0)
    for p in _PROVIDERS:
        data["provider_stats"].setdefault(p, {"success": 0, "failure": 0})
        data["provider_stats"][p].setdefault("success", 0)
        data["provider_stats"][p].setdefault("failure", 0)


def _load() -> dict:
    METRICS_DIR.mkdir(parents=True, exist_ok=True)
    if not METRICS_FILE.exists():
        data = _blank()
        _write(data)
        return data
    try:
        with open(METRICS_FILE, "r", encoding="utf-8") as f:
            data = json.load(f)
        _backfill(data)
        return data
    except (json.JSONDecodeError, OSError, ValueError) as e:
        print(f"[Metrics] Aviso: falha ao ler metrics.json ({e}), usando valores em branco")
        return _blank()


def _write(data: dict) -> None:
    METRICS_DIR.mkdir(parents=True, exist_ok=True)
    tmp = METRICS_FILE.with_suffix(".tmp")
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=2, ensure_ascii=False)
    tmp.replace(METRICS_FILE)


# ------------------------------------------------------------------ #
# Public API
# ------------------------------------------------------------------ #

def load() -> dict:
    with _lock:
        return _load()


def record_cycle(
    biome:           str,
    body_type:       str,
    elapsed_seconds: float,
    provider_events: list,
    retries:         int,
) -> None:
    """Accumulate one completed cycle into metrics.json. Never raises."""
    try:
        with _lock:
            data = _load()
            n    = data["total_cycles"]
            data["total_cycles"] = n + 1
            data["avg_generation_time_seconds"] = round(
                (data["avg_generation_time_seconds"] * n + elapsed_seconds) / (n + 1), 1
            )
            if biome in data["biome_distribution"]:
                data["biome_distribution"][biome] += 1
            if body_type in data["body_type_distribution"]:
                data["body_type_distribution"][body_type] += 1
            for ev in provider_events:
                pkey = _normalize(ev.get("provider", ""))
                if pkey in data["provider_stats"]:
                    field = "success" if ev["success"] else "failure"
                    data["provider_stats"][pkey][field] += 1
            data["total_retries"] += retries
            _write(data)
    except Exception as e:
        print(f"[Metrics] Aviso: falha ao gravar métricas ({e})")


def reset_metrics() -> None:
    """Zero all counters. Never raises."""
    try:
        with _lock:
            _write(_blank())
    except Exception as e:
        print(f"[Metrics] Aviso: falha ao resetar métricas ({e})")
