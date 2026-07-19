"""
Testes unitários para a normalização de body_type / movement_type.

Essa lógica foi pedida sob "parser.py", mas no código real ela vive em
src/prompt/builder.py::_parse_conceito — a função que faz parse e valida o
conceito completo da fase retornado pelo LLM. Aqui testamos exatamente esse
ponto, sem fazer nenhuma chamada de rede (apenas o parser é exercitado).

builder.py é importado normalmente; nenhuma chamada a provider/HTTP ocorre
no import nem em _parse_conceito.
"""
import json

import pytest

from prompt.builder import _parse_conceito


def _make_concept(movement_type="normal", body_type="balanced"):
    """Conceito válido mínimo (todos os 5 prompts com >= 20 caracteres)."""
    return {
        "enemy": {
            "name": "Goblin Bruto",
            "movement_type": movement_type,
            "body_type": body_type,
        },
        "prompts": {
            "npc":                "a fierce goblin warrior wearing rusty armor",
            "far_layer":          "distant misty mountains under a cloudy grey sky",
            "middle_layer":       "rolling green hills dotted with scattered oak trees",
            "intermediary_layer": "a dense forest of tall ancient pine trees in fog",
            "near_layer":         "rocky muddy ground with grass tufts and small bushes",
        },
    }


def _parse(concept: dict) -> dict:
    return _parse_conceito(json.dumps(concept))


# ---------------------------------------------------------------------------
# Normalização de movement_type
# ---------------------------------------------------------------------------
@pytest.mark.parametrize("valid", ["normal", "brutal"])
def test_valid_movement_type_preserved(valid):
    result = _parse(_make_concept(movement_type=valid))
    assert result["enemy"]["movement_type"] == valid


@pytest.mark.parametrize("invalid", ["flying", "", "NORMAL", "teleport", "123"])
def test_invalid_movement_type_defaults_to_normal(invalid):
    result = _parse(_make_concept(movement_type=invalid))
    assert result["enemy"]["movement_type"] == "normal"


# ---------------------------------------------------------------------------
# Normalização de body_type
# ---------------------------------------------------------------------------
@pytest.mark.parametrize("valid", ["balanced", "light", "heavy"])
def test_valid_body_type_preserved(valid):
    result = _parse(_make_concept(body_type=valid))
    assert result["enemy"]["body_type"] == valid


@pytest.mark.parametrize("invalid", ["muscular", "", "HEAVY", "tank", "999"])
def test_invalid_body_type_defaults_to_balanced(invalid):
    result = _parse(_make_concept(body_type=invalid))
    assert result["enemy"]["body_type"] == "balanced"


def test_both_invalid_get_defaulted_independently():
    result = _parse(_make_concept(movement_type="zoom", body_type="chonky"))
    assert result["enemy"]["movement_type"] == "normal"
    assert result["enemy"]["body_type"] == "balanced"


# ---------------------------------------------------------------------------
# Validação estrutural (mesma função)
# ---------------------------------------------------------------------------
def test_missing_enemy_raises():
    concept = _make_concept()
    del concept["enemy"]
    with pytest.raises(ValueError, match="enemy"):
        _parse(concept)


def test_missing_prompts_raises():
    concept = _make_concept()
    del concept["prompts"]
    with pytest.raises(ValueError, match="prompts"):
        _parse(concept)


def test_missing_enemy_subfield_raises():
    concept = _make_concept()
    del concept["enemy"]["body_type"]
    with pytest.raises(ValueError, match="body_type"):
        _parse(concept)


def test_missing_prompt_layer_raises():
    concept = _make_concept()
    del concept["prompts"]["intermediary_layer"]
    with pytest.raises(ValueError, match="intermediary_layer"):
        _parse(concept)


def test_short_prompt_raises():
    concept = _make_concept()
    concept["prompts"]["npc"] = "too short"
    with pytest.raises(ValueError, match="muito curto"):
        _parse(concept)


def test_parses_concept_wrapped_in_markdown():
    concept = _make_concept(movement_type="brutal", body_type="heavy")
    raw = "```json\n" + json.dumps(concept) + "\n```"
    result = _parse_conceito(raw)
    assert result["enemy"]["movement_type"] == "brutal"
    assert result["enemy"]["body_type"] == "heavy"


# ---------------------------------------------------------------------------
# Comprimento mínimo dos prompts visuais
# (o limite real do validador é < 20 caracteres — builder.py:141)
# ---------------------------------------------------------------------------
@pytest.mark.parametrize(
    "field",
    ["npc", "far_layer", "middle_layer", "intermediary_layer", "near_layer"],
)
def test_each_visual_prompt_below_min_length_raises(field):
    """Cada campo de prompt visual presente, mas curto demais (<20), é rejeitado."""
    concept = _make_concept()
    concept["prompts"][field] = "tiny"
    with pytest.raises(ValueError, match="muito curto"):
        _parse(concept)


@pytest.mark.parametrize("short", ["", "x", "short", "a b c d"])
def test_various_short_prompts_rejected(short):
    """Strings sintéticas curtas em um prompt visual disparam ValueError."""
    concept = _make_concept()
    concept["prompts"]["far_layer"] = short
    with pytest.raises(ValueError, match="muito curto"):
        _parse(concept)


def test_prompt_just_below_boundary_raises():
    """19 caracteres (logo abaixo do limite de 20) é rejeitado."""
    concept = _make_concept()
    concept["prompts"]["npc"] = "a" * 19
    with pytest.raises(ValueError, match="muito curto"):
        _parse(concept)


def test_prompt_at_boundary_accepted():
    """20 caracteres (exatamente no limite) é aceito."""
    concept = _make_concept()
    concept["prompts"]["npc"] = "a" * 20
    result = _parse(concept)
    assert result["prompts"]["npc"] == "a" * 20


# ---------------------------------------------------------------------------
# Campos de classificação ausentes → ValueError tratável (nunca KeyError)
# ---------------------------------------------------------------------------
def test_missing_movement_type_raises_valueerror():
    """Falta de movement_type vira ValueError (não KeyError)."""
    concept = _make_concept()
    del concept["enemy"]["movement_type"]
    with pytest.raises(ValueError, match="movement_type"):
        _parse(concept)


def test_missing_classification_never_raises_keyerror():
    """Sem body_type e movement_type, o parser levanta ValueError — e
    explicitamente NÃO propaga KeyError para o orquestrador."""
    concept = _make_concept()
    del concept["enemy"]["body_type"]
    del concept["enemy"]["movement_type"]
    with pytest.raises(ValueError):
        _parse(concept)
    # Garante que o tipo da exceção é ValueError, nunca KeyError.
    try:
        _parse(concept)
    except KeyError:
        pytest.fail("propagou KeyError em vez de ValueError")
    except ValueError:
        pass
