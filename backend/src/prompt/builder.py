import re
import json
import random
import time
import requests
from pathlib import Path

from .providers.groq import GroqProvider
from .providers.gemini import GeminiProvider
from .providers.openrouter import OpenRouterProvider
import cycle_metrics

PROVIDERS = [GroqProvider, OpenRouterProvider, GeminiProvider]

_provider_index = 0  # rotates each call so providers share the load

# Seconds to skip a provider after a 429 rate-limit error.
_RATE_LIMIT_COOLDOWN = 120.0
_provider_cooldowns: dict[str, float] = {}


def _is_rate_limited(name: str) -> bool:
    return time.monotonic() < _provider_cooldowns.get(name, 0.0)


def _set_rate_limited(name: str) -> None:
    _provider_cooldowns[name] = time.monotonic() + _RATE_LIMIT_COOLDOWN

_PROMPTS_PATH = Path(__file__).parent / "prompts.json"
with open(_PROMPTS_PATH, "r", encoding="utf-8") as f:
    _prompts = json.load(f)

VALID_BIOMES = {
    "snow", "desert", "forest", "jungle",
    "swamp", "cave", "crystal", "volcanic",
    "graveyard", "ruins", "mechanical", "corrupted"
}


def gerar_conceito(biome: str) -> dict:
    """
    Uma única chamada ao LLM que retorna o conceito visual completo da fase:
    - enemy: name, movement_type, body_type
    - prompts: npc, far_layer, middle_layer, near_layer

    Retorna o dict completo para ser usado pelo pipeline.
    """
    global _provider_index

    # Validação de fronteira: rejeita biomas inválidos antes de montar o prompt
    # ou chamar qualquer provider. O orquestrador só passa biomas de VALID_BIOMES,
    # mas esta guarda protege chamadas diretas/futuras.
    if biome not in VALID_BIOMES:
        raise ValueError(
            f"Bioma inválido: {biome!r}. Valores aceitos: "
            f"{', '.join(sorted(VALID_BIOMES))}"
        )

    movement_type = random.choice(["normal", "brutal"])
    body_type     = random.choice(["balanced", "light", "heavy"])

    system = _prompts["system_prompt"]
    user   = _prompts["user_prompt"].format(
        biome=biome,
        movement_type=movement_type,
        body_type=body_type,
    )

    # Rotate starting provider each call so they alternate: Groq, OpenRouter, Gemini, ...
    ordered = PROVIDERS[_provider_index:] + PROVIDERS[:_provider_index]
    _provider_index = (_provider_index + 1) % len(PROVIDERS)

    erros = []

    for ProviderClass in ordered:
        try:
            provider = ProviderClass()
        except EnvironmentError as e:
            print(f"[Prompt] {ProviderClass.__name__} ignorado (configuração ausente): {e}")
            erros.append(f"{ProviderClass.__name__}: {e}")
            continue

        if _is_rate_limited(provider.name):
            continue

        try:
            print(f"[Prompt] Tentando provider: {provider.name}")
            texto = provider.complete(system, user)
            dados = _parse_conceito(texto)
            dados["provider"] = provider.name
            # Enforce the randomly chosen values regardless of what the LLM returned
            dados["enemy"]["movement_type"] = movement_type
            dados["enemy"]["body_type"]     = body_type
            print(f"[Prompt] Conceito gerado via {provider.name} — inimigo: {dados['enemy']['name']}")
            cycle_metrics.record_provider(provider.name, "concept", True)
            return dados

        except requests.exceptions.HTTPError as e:
            if e.response is not None and e.response.status_code == 429:
                _set_rate_limited(provider.name)
                print(f"[Prompt] Aviso: {provider.name} em limite de requisições, aguardando {int(_RATE_LIMIT_COOLDOWN)}s")
                erros.append(f"{provider.name}: rate limit")
            else:
                print(f"[Prompt] Aviso: {provider.name} indisponível, tentando próximo (HTTP {e.response.status_code if e.response else e})")
                erros.append(f"{provider.name}: HTTP {e}")
            cycle_metrics.record_provider(provider.name, "concept", False)
            cycle_metrics.record_retry()
            continue
        except Exception as e:
            print(f"[Prompt] Aviso: {provider.name} indisponível, tentando próximo ({e})")
            erros.append(f"{provider.name}: {e}")
            cycle_metrics.record_provider(provider.name, "concept", False)
            cycle_metrics.record_retry()
            continue

    raise RuntimeError("Todos os providers falharam:\n" + "\n".join(erros))


def _parse_conceito(texto: str) -> dict:
    """Parser e validador do JSON retornado pelo LLM."""
    texto = re.sub(r"```json|```", "", texto).strip()

    try:
        dados = json.loads(texto)
    except json.JSONDecodeError:
        match = re.search(r"\{.*\}", texto, re.DOTALL)
        if match:
            dados = json.loads(match.group())
        else:
            raise ValueError(f"JSON inválido na resposta: {texto[:200]}")

    # Valida estrutura obrigatória
    if "enemy" not in dados:
        raise ValueError("Campo 'enemy' ausente")
    if "prompts" not in dados:
        raise ValueError("Campo 'prompts' ausente")

    enemy   = dados["enemy"]
    prompts = dados["prompts"]

    # Valida enemy
    for campo in ["name", "movement_type", "body_type"]:
        if campo not in enemy:
            raise ValueError(f"Campo 'enemy.{campo}' ausente")

    # Valida prompts obrigatórios
    for campo in ["npc", "far_layer", "middle_layer", "intermediary_layer", "near_layer"]:
        if campo not in prompts:
            raise ValueError(f"Campo 'prompts.{campo}' ausente")
        if len(prompts[campo]) < 20:
            raise ValueError(f"Prompt '{campo}' muito curto")

    # Normaliza movement_type e body_type
    if enemy["movement_type"] not in ("normal", "brutal"):
        enemy["movement_type"] = "normal"
    if enemy["body_type"] not in ("balanced", "light", "heavy"):
        enemy["body_type"] = "balanced"

    return dados