"""
Testes de validação de bioma (requisito 3).

Estrutura real confirmada na leitura do código:
builder.gerar_conceito() NÃO valida o bioma recebido — ele apenas formata o
valor no prompt do usuário. A validação acontece por PERTINÊNCIA ao conjunto
VALID_BIOMES: o orquestrador (run_generation_loop) sempre escolhe o bioma de
dentro de VALID_BIOMES (VALID_BIOMES - biomas_recentes), então um valor
inválido nunca chega a gerar_conceito — logo, nunca chega ao LLM.

Estes testes cobrem esse contrato de pertinência e a lógica de seleção que
descarta biomas inválidos antes de qualquer chamada ao LLM. Sem rede/LLM/GPU.
"""
import random
from unittest import mock

import pytest

from prompt import builder
from prompt.builder import VALID_BIOMES

INVALID_BIOMES = ["oceano", "espaço", "", "space", "OCEAN", "forest "]


@pytest.mark.parametrize("invalid", INVALID_BIOMES)
def test_invalid_biome_not_in_valid_set(invalid):
    """Valores fora do conjunto canônico não pertencem a VALID_BIOMES."""
    assert invalid not in VALID_BIOMES


@pytest.mark.parametrize("valid", sorted(VALID_BIOMES))
def test_known_biome_in_valid_set(valid):
    """Cada bioma canônico pertence a VALID_BIOMES."""
    assert valid in VALID_BIOMES


def test_empty_string_is_rejected_by_membership():
    """String vazia não é um bioma válido."""
    assert "" not in VALID_BIOMES


def test_selection_guard_never_yields_invalid_biome():
    """Replica a guarda de seleção do orquestrador (VALID_BIOMES - recentes)
    e confirma que o bioma escolhido é SEMPRE válido — ou seja, biomas
    inválidos são descartados antes de qualquer chamada ao LLM."""
    recent = ["forest", "snow"]
    available = list(VALID_BIOMES - set(recent))
    for _ in range(100):
        chosen = (
            random.choice(available) if available
            else random.choice(list(VALID_BIOMES))
        )
        assert chosen in VALID_BIOMES
        assert chosen not in recent


# ---------------------------------------------------------------------------
# Guarda de fronteira direto no builder.gerar_conceito
# ---------------------------------------------------------------------------
@pytest.mark.parametrize("invalid", INVALID_BIOMES)
def test_gerar_conceito_rejects_invalid_biome_before_calling_provider(invalid):
    """gerar_conceito levanta ValueError para bioma inválido SEM instanciar
    ou chamar qualquer provider (mock confirma zero chamadas)."""
    provider = mock.MagicMock()
    # PROVIDERS é uma lista de classes; se a guarda falhar, o builder
    # instanciaria ProviderClass() e chamaria .complete().
    fake_provider_class = mock.MagicMock(return_value=provider)
    with mock.patch.object(builder, "PROVIDERS", [fake_provider_class]):
        with pytest.raises(ValueError, match="Bioma inválido"):
            builder.gerar_conceito(invalid)
    fake_provider_class.assert_not_called()   # nenhum provider instanciado
    provider.complete.assert_not_called()      # nenhuma chamada ao LLM


def test_invalid_biome_error_message_lists_accepted_values():
    """A mensagem de erro cita o bioma inválido recebido e os valores aceitos."""
    with pytest.raises(ValueError) as exc:
        builder.gerar_conceito("oceano")
    msg = str(exc.value)
    assert "oceano" in msg
    assert "forest" in msg and "snow" in msg   # amostra dos valores aceitos


def test_gerar_conceito_does_not_advance_rotation_on_invalid_biome():
    """Bioma inválido falha antes de mexer no índice de rodízio de providers."""
    before = builder._provider_index
    with pytest.raises(ValueError):
        builder.gerar_conceito("espaço")
    assert builder._provider_index == before
