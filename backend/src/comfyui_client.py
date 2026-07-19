import os
import json
import time
import random
import shutil
import subprocess
import psutil
import requests
from contextlib import contextmanager
from pathlib import Path

COMFYUI_URL          = os.getenv("COMFYUI_URL",          "http://127.0.0.1:8188")
COMFYUI_BAT          = Path(os.getenv("COMFYUI_BAT_PATH",    r"D:\Projetos\PhaseGen\ComfyUI\run.bat"))
COMFYUI_OUTPUT       = Path(os.getenv("COMFYUI_OUTPUT_PATH", r"D:\Projetos\PhaseGen\ComfyUI\ComfyUI\output"))
COMFYUI_INPUT        = Path(os.getenv("COMFYUI_INPUT_PATH",  r"D:\Projetos\PhaseGen\ComfyUI\ComfyUI\input"))
WORKFLOWS_DIR        = Path(__file__).parent.parent / "workflows" / "api"
WORKFLOWS_INPUTS_DIR = Path(__file__).parent.parent / "workflows" / "inputs"

_INPUT_SUBDIRS = ("balanced", "heavy", "light", "far", "middle", "intermediary", "near")


def _resolve_input_path(fname: str) -> "Path | None":
    """Find fname in WORKFLOWS_INPUTS_DIR or any body-type subfolder."""
    direct = WORKFLOWS_INPUTS_DIR / fname
    if direct.exists():
        return direct
    for sub in _INPUT_SUBDIRS:
        candidate = WORKFLOWS_INPUTS_DIR / sub / fname
        if candidate.exists():
            return candidate
    return None

# Number of available reference images per background layer prefix.
# Update these when new reference assets are added to workflows/inputs/.
_BG_REF_COUNTS: dict[str, int] = {
    "far":          2,
    "middle":       2,
    "intermediary": 2,
}

# Primary depth-reference extension per prefix.
# Intermediary files have mixed extensions (index 1 = .png, index 2 = .jpg);
# _resolve_depth_ext() tries alternatives automatically, so both indices work.
_BG_DEPTH_EXT: dict[str, str] = {
    "far":          "jpeg",
    "middle":       "png",
    "intermediary": "png",
}

# Noise-reference filename suffixes.
# _nw (white background)   — all biomes except snow.
# _nm (magenta background) — snow only: chroma key targets specific colours, so
#   using magenta avoids accidentally removing white snow pixels from the output.
_BG_NOISE_SUFFIX         = "nw"
_BG_NOISE_SUFFIX_MAGENTA = "nm"

# Node IDs shared across all background layer workflows (far/mid/intermediary/near).
_BG_NODE_TEXT  = "230"  # CLIPTextEncode positive prompt
_BG_NODE_DEPTH = "228"  # LoadImage depth reference
_BG_NODE_NOISE = "236"  # LoadImage noise reference (mid and intermediary only)
_BG_NODE_SEED  = "225"  # KSampler seed
_BG_NODE_NEG   = "211"  # CLIPTextEncode negative prompt


class ComfyUIClient:

    def __init__(self, base_url: str = COMFYUI_URL):
        self.base_url = base_url
        # Last reference index picked per prefix, to avoid immediate repeats
        # across consecutive cycles within a session (see _pick_bg_ref).
        self._last_bg_ref: dict[str, int] = {}
        self._ensure_comfyui_running()

    # ------------------------------------------------------------------
    # Input image tables
    # ------------------------------------------------------------------

    # Default latent files use the -nw suffix (white-background variant).
    # Snow biome uses the plain latent (no -nw) to avoid chroma key removing white areas.
    _INPUT_IMAGES_REFERENCE = {
        "balanced": {"op": "balanced-reference-op.png", "d": "balanced-reference-d.png", "latent": "balanced-reference-latent-nw.jpg"},
        "light":    {"op": "light-reference-op.png",    "d": "light-reference-d.png",    "latent": "light-reference-latent-nw.jpg"},
        "heavy":    {"op": "heavy-reference-op.png",    "d": "heavy-reference-d.png",    "latent": "heavy-reference-latent-nw.jpg"},
    }

    _INPUT_IMAGES_SPRITESHEET = {
        ("balanced", "normal"): {"op": "balanced-normal-op.png",  "d": "balanced-normal-d.png",  "latent": "balanced-normal-latent-nw.jpg"},
        ("balanced", "brutal"): {"op": "balanced-brute-op.png",   "d": "balanced-brute-d.png",   "latent": "balanced-brute-latent-nw.jpg"},
        ("light",    "normal"): {"op": "light-normal-op.png",     "d": "light-normal-d.png",     "latent": "light-normal-latent-nw.jpg"},
        ("light",    "brutal"): {"op": "light-brute-op.png",      "d": "light-brute-d.png",      "latent": "light-brute-latent-nw.jpg"},
        ("heavy",    "normal"): {"op": "heavy-normal-op.png",     "d": "heavy-normal-d.png",     "latent": "heavy-normal-latent-nw.jpg"},
        ("heavy",    "brutal"): {"op": "heavy-brute-op.png",      "d": "heavy-brute-d.png",      "latent": "heavy-brute-latent-nw.jpg"},
    }

    @staticmethod
    def _char_latent_for_biome(latent_nw: str, biome: str) -> str:
        """Snow uses the plain latent (no -nw); all other biomes use the -nw variant."""
        if biome == "snow":
            return latent_nw.replace("-nw.jpg", ".jpg")
        return latent_nw

    def _get_input_images(self, body_type: str, movement_type: str, biome: str = "") -> dict:
        key = (body_type, movement_type)
        if key not in self._INPUT_IMAGES_SPRITESHEET:
            print(f"[ComfyUI] Aviso: combinação {key} não encontrada, usando balanced/normal")
            key = ("balanced", "normal")
        images = dict(self._INPUT_IMAGES_SPRITESHEET[key])
        images["latent"] = self._char_latent_for_biome(images["latent"], biome)
        return images

    # ------------------------------------------------------------------
    # Validation helpers
    # ------------------------------------------------------------------

    @staticmethod
    def _validate_workflow_nodes(workflow: dict, node_ids: list[str], context: str) -> None:
        """Raise KeyError early if required nodes are absent from the workflow JSON."""
        missing = [nid for nid in node_ids if nid not in workflow]
        if missing:
            raise KeyError(
                f"[ComfyUI] {context}: nós ausentes no workflow: {missing}. "
                f"Verifique se o arquivo JSON do workflow está correto."
            )

    @staticmethod
    def _validate_input_files(filenames: list[str], context: str) -> None:
        """Raise FileNotFoundError early if required reference files are missing from workflows/inputs."""
        missing = [f for f in filenames if _resolve_input_path(f) is None]
        if missing:
            raise FileNotFoundError(
                f"[ComfyUI] {context}: arquivos ausentes em workflows/inputs: {missing}"
            )

    # ------------------------------------------------------------------
    # Dynamic node detection
    # ------------------------------------------------------------------

    @staticmethod
    def _find_ref_frame_nodes(workflow: dict) -> tuple[str, str, str, str]:
        """
        Locate LoadImage nodes for op/d/latent references and the prompt text node
        by inspecting default filenames and KSampler connections.
        Returns (node_op, node_d, node_latent, node_text).
        """
        node_op = node_d = node_latent = node_text = ""

        neg_nid = ""
        for node in workflow.values():
            if node.get("class_type") == "KSampler":
                neg_ref = node["inputs"].get("negative")
                if isinstance(neg_ref, list):
                    neg_nid = str(neg_ref[0])  # link IDs are ints; workflow keys are strings
                break

        for nid, node in workflow.items():
            cls    = node.get("class_type", "")
            inputs = node.get("inputs", {})
            if cls == "LoadImage":
                img = inputs.get("image", "")
                if "-op." in img or "_op." in img:
                    node_op = nid
                elif "-d." in img or "_d." in img:
                    node_d = nid
                elif "-latent." in img or "_latent." in img:
                    node_latent = nid
            elif cls == "CLIPTextEncode" and nid != neg_nid:
                node_text = nid

        return node_op, node_d, node_latent, node_text

    @staticmethod
    def _find_spritesheet_nodes(workflow: dict) -> tuple[str, str, str, str, str]:
        """
        Locate all five LoadImage/text nodes in the spritesheet workflow.
        Body-type images are identified by -op./-d./-latent. filename patterns;
        the remaining LoadImage is the generated reference frame.
        Returns (node_ref, node_op, node_d, node_latent, node_text).
        """
        node_ref = node_op = node_d = node_latent = node_text = ""

        neg_nid = ""
        for node in workflow.values():
            if node.get("class_type") == "KSampler":
                neg_ref = node["inputs"].get("negative")
                if isinstance(neg_ref, list):
                    neg_nid = str(neg_ref[0])
                break

        for nid, node in workflow.items():
            cls    = node.get("class_type", "")
            inputs = node.get("inputs", {})
            if cls == "LoadImage":
                img = inputs.get("image", "")
                if "-op." in img or "_op." in img:
                    node_op = nid
                elif "-d." in img or "_d." in img:
                    node_d = nid
                elif "-latent." in img or "_latent." in img:
                    node_latent = nid
                else:
                    node_ref = nid  # the generated reference frame PNG
            elif cls == "CLIPTextEncode" and nid != neg_nid:
                node_text = nid

        return node_ref, node_op, node_d, node_latent, node_text

    # ------------------------------------------------------------------
    # Character generation
    # ------------------------------------------------------------------

    def generate_reference_frame(self, prompt: str, body_type: str = "balanced", movement_type: str = "normal", biome: str = "") -> list:
        images   = dict(self._INPUT_IMAGES_REFERENCE.get(body_type, self._INPUT_IMAGES_REFERENCE["balanced"]))
        images["latent"] = self._char_latent_for_biome(images["latent"], biome)
        self._validate_input_files(list(images.values()), f"reference_frame/{body_type}")
        workflow = self._load_workflow("api_reference_frame.json")
        node_op, node_d, node_latent, node_text = self._find_ref_frame_nodes(workflow)
        missing = [label for label, nid in [("op", node_op), ("d", node_d), ("latent", node_latent), ("text", node_text)] if not nid]
        if missing:
            raise KeyError(f"[ComfyUI] reference_frame: nós não detectados no workflow: {missing}")
        workflow[node_text]["inputs"]["text"]    = prompt
        workflow[node_op]["inputs"]["image"]     = images["op"]
        workflow[node_d]["inputs"]["image"]      = images["d"]
        workflow[node_latent]["inputs"]["image"] = images["latent"]
        print(f"[ComfyUI] Reference frame — {body_type}: {images['op']}, {images['d']}, {images['latent']}")
        return self._submit_and_wait(workflow)

    def generate_spritesheet(self, prompt: str, reference_path: str, body_type: str = "balanced", movement_type: str = "normal", biome: str = "") -> list:
        images   = self._get_input_images(body_type, movement_type, biome)
        workflow = self._load_workflow("api_spritesheet.json")
        node_ref, node_op, node_d, node_latent, node_text = self._find_spritesheet_nodes(workflow)
        missing = [label for label, nid in [("ref", node_ref), ("op", node_op), ("d", node_d), ("latent", node_latent), ("text", node_text)] if not nid]
        if missing:
            raise KeyError(f"[ComfyUI] spritesheet: nós não detectados no workflow: {missing}")
        self._validate_input_files(list(images.values()), f"spritesheet/{body_type}/{movement_type}")

        ref  = Path(reference_path)
        dest = COMFYUI_INPUT / ref.name
        # try covers the copy so the finally always cleans up, even on interrupt
        try:
            shutil.copy2(ref, dest)
            print(f"[ComfyUI] Referência copiada para input: {ref.name}")
            workflow[node_text]["inputs"]["text"]    = prompt
            workflow[node_ref]["inputs"]["image"]    = ref.name
            workflow[node_op]["inputs"]["image"]     = images["op"]
            workflow[node_d]["inputs"]["image"]      = images["d"]
            workflow[node_latent]["inputs"]["image"] = images["latent"]
            print(f"[ComfyUI] Spritesheet — {body_type}/{movement_type}: {images['op']}, {images['d']}, {images['latent']}")
            return self._submit_and_wait(workflow, timeout=75000)
        finally:
            try:
                dest.unlink(missing_ok=True)
                print(f"[ComfyUI] Referência removida do input: {ref.name}")
            except OSError as e:
                print(f"[ComfyUI] Aviso: falha ao remover referência do input: {e}")

    def generate_full_character(self, prompt_data: dict, ref_transform=None) -> dict:
        prompt        = prompt_data["prompt"]
        body_type     = prompt_data.get("body_type", "balanced")
        movement_type = prompt_data.get("movement_type", "normal")
        biome         = prompt_data.get("biome", "")

        ref_wf                = self._load_workflow("api_reference_frame.json")
        ref_seed              = ref_wf["520"]["inputs"]["seed"]
        ref_negative_prompt   = ref_wf["502"]["inputs"]["text"]

        sheet_wf              = self._load_workflow("api_spritesheet.json")
        sheet_seed            = sheet_wf["57"]["inputs"]["seed"]
        sheet_negative_prompt = sheet_wf["54"]["inputs"]["text"]

        print("[ComfyUI] Gerando reference frame...")
        reference_paths = self.generate_reference_frame(prompt, body_type, movement_type, biome)

        ref_path = next(
            (p for p in reference_paths if Path(p).name.startswith("ReferenceFrame")),
            reference_paths[0]
        )

        if ref_transform is not None:
            ref_path = ref_transform(ref_path)

        self.free_memory()
        self._restart_comfyui()

        print("[ComfyUI] Gerando spritesheet...")
        spritesheet_paths = self.generate_spritesheet(prompt, ref_path, body_type, movement_type, biome)

        return {
            "reference":             reference_paths,
            "spritesheet":           spritesheet_paths,
            "ref_seed":              ref_seed,
            "ref_negative_prompt":   ref_negative_prompt,
            "sheet_seed":            sheet_seed,
            "sheet_negative_prompt": sheet_negative_prompt,
        }

    # ------------------------------------------------------------------
    # Background generation — individual layers
    # ------------------------------------------------------------------

    def generate_background_far(self, prompt: str, ref_idx: int = 1) -> list:
        depth_file = f"far_{ref_idx}_d.{_BG_DEPTH_EXT['far']}"
        workflow   = self._load_workflow("api_far_layer.json")
        self._validate_workflow_nodes(workflow, [_BG_NODE_TEXT, _BG_NODE_DEPTH], "background_far")
        self._validate_input_files([depth_file], "background_far")
        workflow[_BG_NODE_TEXT]["inputs"]["text"]   = prompt
        workflow[_BG_NODE_DEPTH]["inputs"]["image"] = depth_file
        print(f"[ComfyUI] Background far — ref: {depth_file}")
        return self._submit_and_wait(workflow)

    @staticmethod
    def _noise_suffix(biome: str) -> str:
        """Magenta-background refs for snow; white-background for everything else."""
        return _BG_NOISE_SUFFIX_MAGENTA if biome == "snow" else _BG_NOISE_SUFFIX

    def generate_background_mid(self, prompt: str, ref_idx: int = 1, biome: str = "") -> list:
        depth_file = f"middle_{ref_idx}_d.{_BG_DEPTH_EXT['middle']}"
        noise_file = f"middle_{ref_idx}_{self._noise_suffix(biome)}.jpg"
        workflow   = self._load_workflow("api_middle_layer.json")
        self._validate_workflow_nodes(workflow, [_BG_NODE_TEXT, _BG_NODE_DEPTH, _BG_NODE_NOISE], "background_mid")
        self._validate_input_files([depth_file, noise_file], "background_mid")
        workflow[_BG_NODE_TEXT]["inputs"]["text"]   = prompt
        workflow[_BG_NODE_DEPTH]["inputs"]["image"] = depth_file
        workflow[_BG_NODE_NOISE]["inputs"]["image"] = noise_file
        print(f"[ComfyUI] Background mid — ref: {depth_file}, {noise_file}")
        return self._submit_and_wait(workflow)

    @staticmethod
    def _resolve_depth_ext(prefix: str, idx: int) -> str:
        """Return the actual file extension for a depth reference image.
        Falls back through known extensions so mixed-extension sets work."""
        primary = _BG_DEPTH_EXT.get(prefix, "png")
        if _resolve_input_path(f"{prefix}_{idx}_d.{primary}") is not None:
            return primary
        for ext in ("png", "jpg", "jpeg"):
            if ext != primary and _resolve_input_path(f"{prefix}_{idx}_d.{ext}") is not None:
                return ext
        return primary  # let validation report the missing file

    def generate_background_intermediary(self, prompt: str, ref_idx: int = 1, prefix: str = "intermediary", biome: str = "") -> list:
        depth_file = f"{prefix}_{ref_idx}_d.{self._resolve_depth_ext(prefix, ref_idx)}"
        noise_file = f"{prefix}_{ref_idx}_{self._noise_suffix(biome)}.jpg"
        workflow   = self._load_workflow("api_intermediary_layer.json")
        self._validate_workflow_nodes(workflow, [_BG_NODE_TEXT, _BG_NODE_DEPTH, _BG_NODE_NOISE], "background_intermediary")
        self._validate_input_files([depth_file, noise_file], "background_intermediary")
        workflow[_BG_NODE_TEXT]["inputs"]["text"]   = prompt
        workflow[_BG_NODE_DEPTH]["inputs"]["image"] = depth_file
        workflow[_BG_NODE_NOISE]["inputs"]["image"] = noise_file
        print(f"[ComfyUI] Background intermediary — ref: {depth_file}, {noise_file}")
        return self._submit_and_wait(workflow)

    def generate_background_near(self, prompt: str) -> list:
        workflow = self._load_workflow("api_near_layer.json")
        self._validate_workflow_nodes(workflow, [_BG_NODE_TEXT], "background_near")
        workflow[_BG_NODE_TEXT]["inputs"]["text"] = prompt
        print(f"[ComfyUI] Background near — sem referência de imagem")
        return self._submit_and_wait(workflow)

    # ------------------------------------------------------------------
    # Reference image selection
    # ------------------------------------------------------------------

    def _bg_ref_is_valid(self, prefix: str, idx: int, has_noise: bool, noise_suffix: str) -> bool:
        """True if the depth (and, when required, noise) files for this index exist."""
        ext  = self._resolve_depth_ext(prefix, idx)
        d_ok = _resolve_input_path(f"{prefix}_{idx}_d.{ext}") is not None
        n_ok = not has_noise or _resolve_input_path(f"{prefix}_{idx}_{noise_suffix}.jpg") is not None
        return d_ok and n_ok

    def _pick_bg_ref(self, prefix: str, has_noise: bool = False, noise_suffix: str = _BG_NOISE_SUFFIX) -> int:
        """
        Pick a random valid reference index for `prefix`, avoiding an immediate
        repeat of the last index used for the same prefix (anti-repetition,
        mirroring the biome selection). Falls back to 1 if no file is valid.
        """
        count = _BG_REF_COUNTS[prefix]
        valid = [
            i for i in range(1, count + 1)
            if self._bg_ref_is_valid(prefix, i, has_noise, noise_suffix)
        ]
        if not valid:
            print(f"[ComfyUI] Aviso: nenhuma referência válida para '{prefix}', usando índice 1")
            return 1

        # Exclude the last-used index when there is more than one valid option,
        # so consecutive cycles don't keep reusing the same reference.
        last       = self._last_bg_ref.get(prefix)
        candidates = [i for i in valid if i != last] or valid
        idx        = random.choice(candidates)
        self._last_bg_ref[prefix] = idx
        return idx

    def _pick_intermediary_ref(self, biome: str) -> tuple[str, int]:
        """Return (prefix, index) for the intermediary layer."""
        return "intermediary", self._pick_bg_ref("intermediary", has_noise=True, noise_suffix=self._noise_suffix(biome))

    # ------------------------------------------------------------------
    # Full background pipeline
    # ------------------------------------------------------------------

    def generate_full_background(self, prompts: dict, biome: str = "") -> dict:
        """Generate all four background layers. Returns paths and metadata per layer."""
        far_wf   = self._load_workflow("api_far_layer.json")
        mid_wf   = self._load_workflow("api_middle_layer.json")
        inter_wf = self._load_workflow("api_intermediary_layer.json")
        near_wf  = self._load_workflow("api_near_layer.json")

        for label, wf in [("far", far_wf), ("mid", mid_wf), ("intermediary", inter_wf), ("near", near_wf)]:
            self._validate_workflow_nodes(wf, [_BG_NODE_SEED, _BG_NODE_NEG], f"generate_full_background/{label}")

        far_seed              = far_wf[_BG_NODE_SEED]["inputs"]["seed"]
        far_negative_prompt   = far_wf[_BG_NODE_NEG]["inputs"]["text"]
        mid_seed              = mid_wf[_BG_NODE_SEED]["inputs"]["seed"]
        mid_negative_prompt   = mid_wf[_BG_NODE_NEG]["inputs"]["text"]
        inter_seed            = inter_wf[_BG_NODE_SEED]["inputs"]["seed"]
        inter_negative_prompt = inter_wf[_BG_NODE_NEG]["inputs"]["text"]
        near_seed             = near_wf[_BG_NODE_SEED]["inputs"]["seed"]
        near_negative_prompt  = near_wf[_BG_NODE_NEG]["inputs"]["text"]

        noise_sfx               = self._noise_suffix(biome)
        far_ref                 = self._pick_bg_ref("far",    has_noise=False)
        mid_ref                 = self._pick_bg_ref("middle", has_noise=True, noise_suffix=noise_sfx)
        inter_prefix, inter_ref = self._pick_intermediary_ref(biome)
        print(f"[ComfyUI] Referências BG — far:{far_ref}, middle:{mid_ref}, "
              f"intermediary:{inter_prefix}_{inter_ref}, noise_suffix:{noise_sfx}")

        print("[ComfyUI] Gerando background far...")
        far   = self.generate_background_far(prompts["far"]["prompt"], far_ref)
        print("[ComfyUI] Gerando background mid...")
        mid   = self.generate_background_mid(prompts["mid"]["prompt"], mid_ref, biome)
        print("[ComfyUI] Gerando background intermediary...")
        inter = self.generate_background_intermediary(prompts["intermediary"]["prompt"], inter_ref, inter_prefix, biome)
        print("[ComfyUI] Gerando background near...")
        near  = self.generate_background_near(prompts["near"]["prompt"])

        return {
            "far": far, "mid": mid, "intermediary": inter, "near": near,
            "mid_ref_file":         f"middle_{mid_ref}_d",
            "inter_ref_file":       f"{inter_prefix}_{inter_ref}_d",
            "far_seed":             far_seed,   "far_negative_prompt":   far_negative_prompt,
            "mid_seed":             mid_seed,   "mid_negative_prompt":   mid_negative_prompt,
            "inter_seed":           inter_seed, "inter_negative_prompt": inter_negative_prompt,
            "near_seed":            near_seed,  "near_negative_prompt":  near_negative_prompt,
        }

    # ------------------------------------------------------------------
    # Internal helpers
    # ------------------------------------------------------------------

    def _ensure_comfyui_running(self):
        try:
            r = requests.get(f"{self.base_url}/system_stats", timeout=3)
            if r.status_code == 200:
                print("[ComfyUI] Já está rodando")
                return
        except requests.exceptions.ConnectionError:
            pass
        print("[ComfyUI] Iniciando...")
        self._start_comfyui()
        self._wait_for_comfyui_ready()
        print("[ComfyUI] Pronto")

    def _start_comfyui(self):
        subprocess.Popen(
            str(COMFYUI_BAT),
            cwd=str(COMFYUI_BAT.parent),
            shell=True,
            creationflags=subprocess.CREATE_NEW_CONSOLE,
        )

    def _restart_comfyui(self):
        print("[ComfyUI] Reiniciando para liberar VRAM...")
        for proc in psutil.process_iter(['pid', 'cmdline']):
            try:
                cmdline = proc.info.get('cmdline') or []
                if any('main.py' in c for c in cmdline) and any('ComfyUI' in c for c in cmdline):
                    proc.kill()
                    print(f"[ComfyUI] Processo {proc.pid} encerrado")
                    break
            except (psutil.NoSuchProcess, psutil.AccessDenied):
                continue
        time.sleep(3)
        self._start_comfyui()
        print("[ComfyUI] Aguardando ComfyUI reiniciar...")
        self._wait_for_comfyui_ready()
        print("[ComfyUI] ComfyUI pronto")

    def free_memory(self):
        try:
            requests.post(f"{self.base_url}/free",
                json={"unload_models": True, "free_memory": True}, timeout=10)
            print("[ComfyUI] VRAM liberada, aguardando...")
            time.sleep(15)
            requests.post(f"{self.base_url}/free",
                json={"unload_models": True, "free_memory": True}, timeout=10)
            time.sleep(5)
            print("[ComfyUI] VRAM pronta para próximo job")
        except Exception as e:
            print(f"[ComfyUI] Aviso: não foi possível liberar VRAM: {e}")

    def _load_workflow(self, filename: str) -> dict:
        path = WORKFLOWS_DIR / filename
        if not path.exists():
            raise FileNotFoundError(f"[ComfyUI] Workflow não encontrado: {path}")
        try:
            with open(path, "r", encoding="utf-8") as f:
                return json.load(f)
        except json.JSONDecodeError as e:
            raise ValueError(f"[ComfyUI] JSON inválido no workflow '{filename}': {e}") from e

    @contextmanager
    def _stage_inputs(self, filenames: list[str]):
        """
        Copy workflow input images from workflows/inputs to ComfyUI/input before
        dispatching a job, then delete only the copied files in the finally block.
        Files not present in workflows/inputs (e.g. dynamically generated PNGs)
        are silently skipped — their own copy/cleanup logic handles them.
        """
        staged: list[Path] = []
        for fname in filenames:
            src = _resolve_input_path(fname)
            if src is None:
                continue
            dst = COMFYUI_INPUT / Path(fname).name
            try:
                shutil.copy2(src, dst)
                staged.append(dst)
            except OSError as e:
                print(f"[ComfyUI] Aviso: falha ao copiar {fname} para input: {e}")
        try:
            yield
        finally:
            for dst in staged:
                try:
                    dst.unlink(missing_ok=True)
                except OSError as e:
                    print(f"[ComfyUI] Aviso: falha ao remover {dst.name} do input: {e}")

    @staticmethod
    def _is_vram_error(e: Exception) -> bool:
        msg = str(e)
        return (
            "Could not allocate tensor" in msg
            or "not enough GPU video memory" in msg
            or "CUDA out of memory" in msg
            or "out of memory" in msg.lower() and "memory" in msg.lower()
        )

    def _submit_and_wait(self, workflow: dict, timeout: int = 80000) -> list[str]:
        to_stage = [
            node["inputs"]["image"]
            for node in workflow.values()
            if node.get("class_type") == "LoadImage" and node.get("inputs", {}).get("image")
        ]
        with self._stage_inputs(to_stage):
            for attempt in range(2):
                try:
                    prompt_id = self._submit(workflow)
                    print(f"[ComfyUI] Job submetido: {prompt_id}")
                    self._wait_for_completion(prompt_id, timeout)
                    print(f"[ComfyUI] Job concluído: {prompt_id}")
                    return self._get_output_paths(prompt_id)
                except RuntimeError as e:
                    if attempt == 0 and self._is_vram_error(e):
                        print(f"[ComfyUI] Erro de VRAM detectado — reiniciando ComfyUI e tentando novamente...")
                        self._restart_comfyui()
                        continue
                    raise

    def _submit(self, workflow: dict) -> str:
        response = requests.post(
            f"{self.base_url}/prompt",
            json={"prompt": workflow},
            timeout=30,
        )
        if not response.ok:
            print(f"[ComfyUI] Erro {response.status_code} response: {response.text}")
        response.raise_for_status()
        data = response.json()
        if "prompt_id" not in data:
            raise ValueError(f"[ComfyUI] Resposta inesperada do servidor (sem 'prompt_id'): {data}")
        return data["prompt_id"]

    def _wait_for_completion(self, prompt_id: str, timeout: int):
        start = time.time()
        while True:
            if time.time() - start > timeout:
                raise TimeoutError(f"Job {prompt_id} excedeu {timeout}s")
            history = requests.get(f"{self.base_url}/history/{prompt_id}", timeout=10).json()
            if prompt_id in history:
                status = history[prompt_id].get("status", {})
                if status.get("completed"):
                    return
                if status.get("status_str") == "error":
                    messages = status.get("messages", [])
                    erro_msg = next(
                        (m[1].get("exception_message", "") for m in messages if m[0] == "execution_error"),
                        "erro desconhecido"
                    )
                    raise RuntimeError(f"ComfyUI erro no job {prompt_id}: {erro_msg}")
            time.sleep(2)

    def _get_output_paths(self, prompt_id: str) -> list[str]:
        history = requests.get(f"{self.base_url}/history/{prompt_id}", timeout=10).json()
        if prompt_id not in history:
            raise KeyError(f"[ComfyUI] prompt_id {prompt_id!r} não encontrado no histórico")
        outputs = history[prompt_id].get("outputs", {})
        paths = []
        for node_output in outputs.values():
            for image in node_output.get("images", []):
                if image.get("type") != "output":
                    continue
                subfolder = image.get("subfolder", "")
                filename  = image.get("filename", "")
                if not filename:
                    continue
                full_path = COMFYUI_OUTPUT / subfolder / filename if subfolder else COMFYUI_OUTPUT / filename
                if not full_path.exists():
                    raise FileNotFoundError(f"Imagem não encontrada: {full_path}")
                paths.append(str(full_path))
                print(f"[ComfyUI] Output: {full_path}")
        return paths

    def _wait_for_comfyui_ready(self, timeout: int = 120):
        start = time.time()
        while True:
            if time.time() - start > timeout:
                raise TimeoutError("ComfyUI não ficou disponível após reinício")
            try:
                r = requests.get(f"{self.base_url}/system_stats", timeout=3)
                if r.status_code == 200:
                    time.sleep(5)
                    return
            except requests.exceptions.ConnectionError:
                pass
            time.sleep(3)

    @staticmethod
    def _random_seed() -> int:
        return random.randint(0, 2**32)
