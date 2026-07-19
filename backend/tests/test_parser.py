"""
Testes unitários para src/prompt/parser.py

Cobrem o contrato de parser.parse():
  - parse de JSON válido (direto, em bloco markdown e embutido em texto)
  - JSON inválido / não extraível
  - campos obrigatórios ausentes
  - sanitização contra injeção de prompt (termos bloqueados)

parser.parse() valida apenas o par {prompt, negative_prompt}. A normalização
de body_type/movement_type NÃO acontece aqui — ela vive em
builder._parse_conceito e é testada em test_concept_normalization.py.

Sem dependências externas: parser.py importa apenas json e re.
"""
import pytest

from prompt import parser


# Um prompt "limpo" com >= 20 caracteres e sem termos bloqueados.
VALID_PROMPT = "a beautiful dark forest scene at dusk"


# ---------------------------------------------------------------------------
# JSON válido
# ---------------------------------------------------------------------------
def test_parse_valid_json_returns_dict():
    raw = '{"prompt": "%s", "negative_prompt": "blurry, low quality"}' % VALID_PROMPT
    result = parser.parse(raw)
    assert result["prompt"] == VALID_PROMPT
    assert result["negative_prompt"] == "blurry, low quality"


def test_parse_strips_markdown_fences():
    raw = '```json\n{"prompt": "%s", "negative_prompt": "x"}\n```' % VALID_PROMPT
    result = parser.parse(raw)
    assert result["prompt"] == VALID_PROMPT


def test_parse_extracts_json_embedded_in_text():
    raw = (
        'Sure! Here is the result you asked for:\n'
        '{"prompt": "%s", "negative_prompt": "ugly"}\n'
        'Hope it helps.' % VALID_PROMPT
    )
    result = parser.parse(raw)
    assert result["prompt"] == VALID_PROMPT
    assert result["negative_prompt"] == "ugly"


def test_parse_preserves_extra_keys():
    raw = '{"prompt": "%s", "negative_prompt": "x", "seed": 42}' % VALID_PROMPT
    result = parser.parse(raw)
    assert result["seed"] == 42


# ---------------------------------------------------------------------------
# JSON inválido
# ---------------------------------------------------------------------------
def test_parse_non_json_raises():
    with pytest.raises(ValueError, match="extrair JSON"):
        parser.parse("this is definitely not json at all")


def test_parse_json_array_raises():
    # Uma lista é JSON válido, mas parser exige um objeto (dict).
    with pytest.raises(ValueError, match="extrair JSON"):
        parser.parse("[1, 2, 3]")


def test_parse_empty_string_raises():
    with pytest.raises(ValueError):
        parser.parse("")


# ---------------------------------------------------------------------------
# Campos obrigatórios ausentes
# ---------------------------------------------------------------------------
def test_parse_missing_negative_prompt_raises():
    raw = '{"prompt": "%s"}' % VALID_PROMPT
    with pytest.raises(ValueError, match="ausentes"):
        parser.parse(raw)


def test_parse_missing_prompt_raises():
    raw = '{"negative_prompt": "blurry"}'
    with pytest.raises(ValueError, match="ausentes"):
        parser.parse(raw)


def test_parse_prompt_too_short_raises():
    raw = '{"prompt": "short", "negative_prompt": "x"}'
    with pytest.raises(ValueError, match="muito curto"):
        parser.parse(raw)


# ---------------------------------------------------------------------------
# Sanitização contra injeção de prompt
# ---------------------------------------------------------------------------
@pytest.mark.parametrize(
    "injected_prompt",
    [
        "a forest <script>alert(1)</script> scene",   # '<' e '>'
        "a javascript powered forest scene here",      # 'javascript'
        "please visit http server forest scene",       # 'http'
        "use curl to fetch the forest scene now",      # 'curl'
    ],
)
def test_parse_blocks_injection_terms(injected_prompt):
    raw = '{"prompt": "%s", "negative_prompt": "x"}' % injected_prompt
    with pytest.raises(ValueError, match="bloqueado"):
        parser.parse(raw)


def test_parse_blocked_term_only_checked_in_prompt():
    # Termos bloqueados no negative_prompt NÃO devem barrar o parse.
    raw = '{"prompt": "%s", "negative_prompt": "no http or curl here"}' % VALID_PROMPT
    result = parser.parse(raw)
    assert result["prompt"] == VALID_PROMPT
