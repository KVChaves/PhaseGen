"""
Testes de rotação de providers e cooldown de rate-limit (requisito 2),
mais o tratamento de conceito malformado sem propagar KeyError (requisito 4).

Toda a interação com os providers é simulada com unittest.mock / classes
falsas que herdam de BaseProvider — nenhuma chamada real ao LLM, rede ou GPU.

Estrutura real exercitada (confirmada na leitura de builder.py /
objective_builder.py):
  - PROVIDERS: lista de classes de provider, percorrida em rodízio a partir
    de um índice de módulo que avança a cada chamada.
  - Em HTTP 429, o provider entra em cooldown (_provider_cooldowns) por
    _RATE_LIMIT_COOLDOWN segundos e é pulado por _is_rate_limited enquanto ativo.
  - gerar_conceito: levanta RuntimeError se todos falham/estão em cooldown.
  - gerar_objetivo: retorna FALLBACK (nunca levanta) se todos falham.
  - O "aguardar antes de retentar" é o próprio cooldown: o provider só volta a
    ser chamado depois que time.monotonic() ultrapassa o timestamp de retomada.
"""
import json
from unittest import mock

import pytest
import requests

from prompt import builder
from prompt import objective_builder
from prompt.providers.base import BaseProvider


# ---------------------------------------------------------------------------
# Infraestrutura de mock
# ---------------------------------------------------------------------------
_VALID_PROMPTS = {
    "npc":                "a fierce goblin warrior wearing rusty battered armor",
    "far_layer":          "distant misty mountains under a grey overcast sky",
    "middle_layer":       "rolling green hills with scattered ancient oak trees",
    "intermediary_layer": "a dense dark forest of tall ancient pine trees",
    "near_layer":         "rocky muddy ground with grass tufts and small bushes",
}


def _concept_text(enemy: dict | None = None) -> str:
    """JSON de conceito válido (5 prompts >= 20 chars)."""
    enemy = enemy or {"name": "Goblin", "movement_type": "normal", "body_type": "balanced"}
    return json.dumps({"enemy": enemy, "prompts": dict(_VALID_PROMPTS)})


def _objective_text() -> str:
    return json.dumps({"type": "ELIMINATE_ALL", "params": {}})


def _http_error(status: int) -> requests.exceptions.HTTPError:
    """Constrói um HTTPError carregando uma resposta com o status dado."""
    resp = requests.Response()
    resp.status_code = status
    return requests.exceptions.HTTPError(response=resp)


def _raise_429():
    raise _http_error(429)


def _raise_generic():
    raise RuntimeError("provider indisponível")


def _make_provider(name: str, behavior, calls: list):
    """Cria uma classe de provider falsa cujo .complete() registra a chamada
    em `calls` e executa `behavior` (que retorna texto ou levanta exceção)."""
    class _P(BaseProvider):
        def complete(self, system, user):
            calls.append(name)
            return behavior()

    _P.__name__ = name
    _P.__qualname__ = name
    return _P


class _Clock:
    """Relógio monotônico falso e controlável."""
    def __init__(self, t: float = 1000.0):
        self.t = t

    def __call__(self) -> float:
        return self.t

    def advance(self, dt: float) -> None:
        self.t += dt


# ---------------------------------------------------------------------------
# Fixtures
# ---------------------------------------------------------------------------
@pytest.fixture(autouse=True)
def _isolate_module_state():
    """Salva/zera/restaura o estado global de rodízio e cooldown dos dois
    módulos para que cada teste seja totalmente independente."""
    saved = (
        builder._provider_index,
        dict(builder._provider_cooldowns),
        objective_builder._objective_provider_index,
        dict(objective_builder._provider_cooldowns),
    )
    builder._provider_index = 0
    builder._provider_cooldowns.clear()
    objective_builder._objective_provider_index = 0
    objective_builder._provider_cooldowns.clear()
    yield
    builder._provider_index = saved[0]
    builder._provider_cooldowns.clear()
    builder._provider_cooldowns.update(saved[1])
    objective_builder._objective_provider_index = saved[2]
    objective_builder._provider_cooldowns.clear()
    objective_builder._provider_cooldowns.update(saved[3])


@pytest.fixture
def clock():
    """Patcheia time.monotonic (compartilhado pelos dois módulos) por um relógio
    controlável, permitindo simular a passagem do cooldown de forma determinística."""
    c = _Clock()
    with mock.patch.object(builder.time, "monotonic", c):
        yield c


# ---------------------------------------------------------------------------
# Requisito 2 — rotação após rate limit (ConceptBuilder)
# ---------------------------------------------------------------------------
def test_rotation_uses_next_provider_on_429():
    """Provider primário em 429 → o próximo da ordem de rodízio é usado."""
    calls = []
    A = _make_provider("ProviderA", _raise_429, calls)
    B = _make_provider("ProviderB", lambda: _concept_text(), calls)
    C = _make_provider("ProviderC", lambda: _concept_text(), calls)
    with mock.patch.object(builder, "PROVIDERS", [A, B, C]):
        result = builder.gerar_conceito("forest")
    assert result["provider"] == "ProviderB"
    assert calls == ["ProviderA", "ProviderB"]   # A tentado, depois B
    assert builder._is_rate_limited("ProviderA")  # A entrou em cooldown


def test_rotation_uses_next_provider_on_generic_error():
    """Falha genérica (não-429) também rotaciona para o próximo provider."""
    calls = []
    A = _make_provider("ProviderA", _raise_generic, calls)
    B = _make_provider("ProviderB", lambda: _concept_text(), calls)
    with mock.patch.object(builder, "PROVIDERS", [A, B]):
        result = builder.gerar_conceito("forest")
    assert result["provider"] == "ProviderB"
    assert calls == ["ProviderA", "ProviderB"]
    # Erro genérico NÃO aplica cooldown (só 429 aplica).
    assert not builder._is_rate_limited("ProviderA")


def test_failed_provider_enters_cooldown_and_expires(clock):
    """Após 429, o provider fica em cooldown; passado _RATE_LIMIT_COOLDOWN,
    o cooldown expira."""
    calls = []
    A = _make_provider("ProviderA", _raise_429, calls)
    B = _make_provider("ProviderB", lambda: _concept_text(), calls)
    with mock.patch.object(builder, "PROVIDERS", [A, B]):
        builder.gerar_conceito("forest")
    assert builder._is_rate_limited("ProviderA") is True
    clock.advance(builder._RATE_LIMIT_COOLDOWN + 1)
    assert builder._is_rate_limited("ProviderA") is False


def test_cooled_down_provider_skipped_on_next_call(clock):
    """Enquanto o cooldown está ativo, o provider que falhou não é chamado
    novamente — mesmo quando volta a ser o primeiro da ordem de rodízio."""
    calls = []
    A = _make_provider("ProviderA", _raise_429, calls)
    B = _make_provider("ProviderB", lambda: _concept_text(), calls)
    C = _make_provider("ProviderC", lambda: _concept_text(), calls)
    with mock.patch.object(builder, "PROVIDERS", [A, B, C]):
        builder.gerar_conceito("forest")     # A(429) → cooldown, B ok
        builder._provider_index = 0          # força A como primeiro de novo
        calls.clear()
        result = builder.gerar_conceito("forest")
    assert "ProviderA" not in calls          # pulado via cooldown
    assert result["provider"] == "ProviderB"
    assert calls == ["ProviderB"]


def test_provider_retried_after_cooldown_expires(clock):
    """Depois que o cooldown expira, o provider volta a ser chamado e usado."""
    calls = []
    state = {"first": True}

    def flaky():
        if state["first"]:
            state["first"] = False
            raise _http_error(429)
        return _concept_text()

    A = _make_provider("ProviderA", flaky, calls)
    B = _make_provider("ProviderB", lambda: _concept_text(), calls)
    with mock.patch.object(builder, "PROVIDERS", [A, B]):
        r1 = builder.gerar_conceito("forest")          # A(429) → cooldown, B ok
        assert r1["provider"] == "ProviderB"
        clock.advance(builder._RATE_LIMIT_COOLDOWN + 1)  # cooldown expira
        builder._provider_index = 0
        calls.clear()
        r2 = builder.gerar_conceito("forest")          # A volta a ser elegível
    assert r2["provider"] == "ProviderA"
    assert calls == ["ProviderA"]


def test_all_providers_cooled_down_raises_without_calling(clock):
    """Se TODOS estão em cooldown, nenhum provider é chamado (o sistema
    'aguarda' o cooldown) e gerar_conceito levanta RuntimeError."""
    calls = []
    A = _make_provider("ProviderA", lambda: _concept_text(), calls)
    B = _make_provider("ProviderB", lambda: _concept_text(), calls)
    with mock.patch.object(builder, "PROVIDERS", [A, B]):
        builder._set_rate_limited("ProviderA")
        builder._set_rate_limited("ProviderB")
        with pytest.raises(RuntimeError, match="Todos os providers falharam"):
            builder.gerar_conceito("forest")
    assert calls == []   # nenhuma chamada ao LLM enquanto em cooldown


def test_all_providers_fail_raises_runtimeerror():
    """Sem nenhum provider bem-sucedido, gerar_conceito levanta RuntimeError."""
    calls = []
    A = _make_provider("ProviderA", _raise_generic, calls)
    B = _make_provider("ProviderB", _raise_generic, calls)
    with mock.patch.object(builder, "PROVIDERS", [A, B]):
        with pytest.raises(RuntimeError, match="Todos os providers falharam"):
            builder.gerar_conceito("forest")
    assert calls == ["ProviderA", "ProviderB"]


# ---------------------------------------------------------------------------
# Requisito 4 — conceito sem campos de classificação (nível do orquestrador)
# ---------------------------------------------------------------------------
def test_malformed_concept_skips_provider_without_keyerror():
    """Um provider que devolve conceito SEM body_type causa ValueError interno
    (capturado), rotaciona para o próximo provider e NÃO propaga KeyError."""
    calls = []

    def missing_body_type():
        return _concept_text(enemy={"name": "Goblin", "movement_type": "normal"})

    A = _make_provider("ProviderA", missing_body_type, calls)
    B = _make_provider("ProviderB", lambda: _concept_text(), calls)
    with mock.patch.object(builder, "PROVIDERS", [A, B]):
        result = builder.gerar_conceito("forest")   # não deve levantar KeyError
    assert result["provider"] == "ProviderB"
    assert calls == ["ProviderA", "ProviderB"]


# ---------------------------------------------------------------------------
# Requisito 2 — rotação e cooldown no ObjectiveBuilder
# ---------------------------------------------------------------------------
_ENEMY = {"name": "Goblin", "body_type": "heavy", "movement_type": "normal"}


def test_objective_rotation_on_429():
    """gerar_objetivo: provider em 429 → próximo provider gera o objetivo."""
    calls = []
    A = _make_provider("ProviderA", _raise_429, calls)
    B = _make_provider("ProviderB", lambda: _objective_text(), calls)
    with mock.patch.object(objective_builder, "PROVIDERS", [A, B]):
        result = objective_builder.gerar_objetivo(_ENEMY)
    assert result["type"] == "ELIMINATE_ALL"
    assert calls == ["ProviderA", "ProviderB"]
    assert objective_builder._is_rate_limited("ProviderA")


def test_objective_all_cooled_returns_fallback_without_calling(clock):
    """gerar_objetivo: todos em cooldown → retorna FALLBACK sem chamar provider
    e sem levantar exceção."""
    calls = []
    A = _make_provider("ProviderA", lambda: _objective_text(), calls)
    B = _make_provider("ProviderB", lambda: _objective_text(), calls)
    with mock.patch.object(objective_builder, "PROVIDERS", [A, B]):
        objective_builder._set_rate_limited("ProviderA")
        objective_builder._set_rate_limited("ProviderB")
        result = objective_builder.gerar_objetivo(_ENEMY)
    assert result == objective_builder.FALLBACK
    assert calls == []


def test_objective_never_raises_when_all_fail():
    """gerar_objetivo nunca propaga exceção: todos falhando → FALLBACK."""
    calls = []
    A = _make_provider("ProviderA", _raise_generic, calls)
    B = _make_provider("ProviderB", _raise_generic, calls)
    with mock.patch.object(objective_builder, "PROVIDERS", [A, B]):
        result = objective_builder.gerar_objetivo(_ENEMY)
    assert result["type"] == "ELIMINATE_ALL"
    assert calls == ["ProviderA", "ProviderB"]
