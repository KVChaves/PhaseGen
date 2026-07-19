import re
import json
import time
import requests
from pathlib import Path

from .providers.groq import GroqProvider
from .providers.gemini import GeminiProvider
from .providers.openrouter import OpenRouterProvider
import cycle_metrics

PROVIDERS = [GroqProvider, OpenRouterProvider, GeminiProvider]

# Seconds to skip a provider after it returns a 429 rate-limit error.
_RATE_LIMIT_COOLDOWN = 120.0
_provider_cooldowns: dict[str, float] = {}  # provider_name -> resume timestamp


def _is_rate_limited(name: str) -> bool:
    return time.monotonic() < _provider_cooldowns.get(name, 0.0)


def _set_rate_limited(name: str) -> None:
    _provider_cooldowns[name] = time.monotonic() + _RATE_LIMIT_COOLDOWN

VALID_TYPES = {
    "ELIMINATE_ALL", "ELIMINATE_COUNT", "ELIMINATE_FAST",
    "ELIMINATE_WITHOUT_DAMAGE", "ELIMINATE_BODYTYPE", "LAST_STANDING",
    "SURVIVE_TIME", "SURVIVE_LOW_HP", "SURVIVE_WAVES",
}

# Required params per type: list of (field_name, python_type, min, max)
PARAM_RULES = {
    "ELIMINATE_COUNT":    [("count",      int, 3,  8)],
    "ELIMINATE_FAST":     [("time_limit", int, 30, 120)],
    "ELIMINATE_BODYTYPE": [("body_type",  str, None, None)],
    "SURVIVE_TIME":       [("duration",   int, 30, 90)],
    "SURVIVE_LOW_HP":     [("duration",   int, 10, 30)],
    "SURVIVE_WAVES":      [("waves",      int, 2,  4)],
}

VALID_BODY_TYPES = {"heavy", "balanced", "light"}

FALLBACK: dict = {
    "type":   "ELIMINATE_ALL",
    "params": {},
}

_PROMPTS_PATH = Path(__file__).parent / "objective_prompt.json"
with open(_PROMPTS_PATH, "r", encoding="utf-8") as _f:
    _prompts = json.load(_f)

_objective_provider_index = 0
_intro_provider_index     = 0

INTRO_SYSTEM = (
    "You are an enemy in a 2D beat-em-up game. The player just entered your territory. "
    "Generate exactly 1 to 2 sentences in Brazilian Portuguese, aggressive and taunting tone, "
    "as if you are speaking directly to the player. "
    "Return ONLY the speech text. No quotes. No markdown. No explanation."
)


def gerar_objetivo(enemy: dict) -> dict:
    """
    Makes a single LLM call to generate a procedural objective for the phase.
    Always returns a valid dict — never raises.
    """
    global _objective_provider_index

    system = _prompts["system_prompt"]
    user   = _prompts["user_prompt"].format(
        enemy_name=enemy.get("name",          "enemy"),
        body_type= enemy.get("body_type",     "balanced"),
        movement_type=enemy.get("movement_type", "normal"),
    )

    ordered = PROVIDERS[_objective_provider_index:] + PROVIDERS[:_objective_provider_index]
    _objective_provider_index = (_objective_provider_index + 1) % len(PROVIDERS)

    for ProviderClass in ordered:
        try:
            provider = ProviderClass()
        except EnvironmentError as e:
            print(f"[Objective] {ProviderClass.__name__} ignorado: {e}")
            continue
        if _is_rate_limited(provider.name):
            continue
        try:
            texto   = provider.complete(system, user)
            result  = _parse_objetivo(texto)
            print(f"[Objective] Objetivo gerado via {provider.name}: {result['type']}")
            cycle_metrics.record_provider(provider.name, "objective", True)
            return result
        except requests.exceptions.HTTPError as e:
            if e.response is not None and e.response.status_code == 429:
                _set_rate_limited(provider.name)
                print(f"[Objective] Aviso: {provider.name} em limite de requisições, aguardando {int(_RATE_LIMIT_COOLDOWN)}s")
            else:
                status = e.response.status_code if e.response is not None else "?"
                print(f"[Objective] Aviso: {provider.name} indisponível, tentando próximo (HTTP {status})")
            cycle_metrics.record_provider(provider.name, "objective", False)
            cycle_metrics.record_retry()
            continue
        except Exception as e:
            print(f"[Objective] Aviso: {provider.name} indisponível, tentando próximo ({e})")
            cycle_metrics.record_provider(provider.name, "objective", False)
            cycle_metrics.record_retry()
            continue

    print("[Objective] Aviso: todos os providers falharam — usando fallback ELIMINATE_ALL")
    return FALLBACK.copy()


def gerar_intro_speech(enemy: dict) -> str:
    """
    Makes a single LLM call to generate a short in-character speech line from the enemy.
    Returns the speech string, or empty string on failure — never raises.
    """
    global _intro_provider_index

    user = (
        f"Seu nome é {enemy.get('name', 'inimigo')}. "
        f"Tipo de corpo: {enemy.get('body_type', 'balanced')}. "
        f"Movimento: {enemy.get('movement_type', 'normal')}. "
        "Gere sua fala de introdução."
    )

    ordered = PROVIDERS[_intro_provider_index:] + PROVIDERS[:_intro_provider_index]
    _intro_provider_index = (_intro_provider_index + 1) % len(PROVIDERS)

    for ProviderClass in ordered:
        try:
            provider = ProviderClass()
        except EnvironmentError as e:
            print(f"[IntroSpeech] {ProviderClass.__name__} ignorado: {e}")
            continue
        if _is_rate_limited(provider.name):
            continue
        try:
            texto = provider.complete(INTRO_SYSTEM, user)
            texto = texto.strip().strip('"').strip("'").strip()
            if texto:
                print(f"[IntroSpeech] Gerado via {provider.name}: {texto[:60]}...")
                cycle_metrics.record_provider(provider.name, "intro_speech", True)
                return texto
        except requests.exceptions.HTTPError as e:
            if e.response is not None and e.response.status_code == 429:
                _set_rate_limited(provider.name)
                print(f"[IntroSpeech] Aviso: {provider.name} em limite de requisições, aguardando {int(_RATE_LIMIT_COOLDOWN)}s")
            else:
                status = e.response.status_code if e.response is not None else "?"
                print(f"[IntroSpeech] Aviso: {provider.name} indisponível, tentando próximo (HTTP {status})")
            cycle_metrics.record_provider(provider.name, "intro_speech", False)
            cycle_metrics.record_retry()
            continue
        except Exception as e:
            print(f"[IntroSpeech] Aviso: {provider.name} indisponível, tentando próximo ({e})")
            cycle_metrics.record_provider(provider.name, "intro_speech", False)
            cycle_metrics.record_retry()
            continue

    print("[IntroSpeech] Aviso: todos os providers falharam — sem fala de introdução")
    return ""


def _parse_objetivo(texto: str) -> dict:
    """Parses, validates, and normalises the LLM JSON response."""
    texto = re.sub(r"```json|```", "", texto).strip()

    try:
        dados = json.loads(texto)
    except json.JSONDecodeError:
        match = re.search(r"\{.*\}", texto, re.DOTALL)
        if match:
            try:
                dados = json.loads(match.group())
            except json.JSONDecodeError:
                return FALLBACK.copy()
        else:
            return FALLBACK.copy()

    if not isinstance(dados, dict):
        return FALLBACK.copy()

    obj_type = dados.get("type", "")
    if obj_type not in VALID_TYPES:
        return FALLBACK.copy()

    params = dados.get("params", {})
    if not isinstance(params, dict):
        params = {}

    # Validate and coerce required params
    for field, field_type, lo, hi in PARAM_RULES.get(obj_type, []):
        val = params.get(field)
        if val is None:
            return FALLBACK.copy()
        try:
            val = field_type(val)
        except (TypeError, ValueError):
            return FALLBACK.copy()

        if field_type is str:
            if field == "body_type" and val not in VALID_BODY_TYPES:
                return FALLBACK.copy()
        else:
            if lo is not None:
                val = max(lo, val)
            if hi is not None:
                val = min(hi, val)

        params[field] = val

    return {
        "type":   obj_type,
        "params": params,
    }
