"""
Testes de localização dinâmica de nós nos workflows do ComfyUI:
ComfyUIClient._find_ref_frame_nodes e _find_spritesheet_nodes.

Usa dicionários sintéticos representando workflows (não arquivos reais).
São staticmethods — chamadas diretamente, sem instanciar o cliente (e portanto
sem nenhuma conexão de rede ou ao ComfyUI real).

DIVERGÊNCIA documentada (vs. enunciado "levanta exceção clara"):
quando um nó esperado NÃO é encontrado, estas funções NÃO levantam exceção —
elas retornam string vazia ("") na posição correspondente. A validação/erro
fica a cargo do chamador (generate_reference_frame / generate_spritesheet),
que checa os IDs vazios e levanta KeyError. Os testes abaixo verificam o
comportamento REAL (retorno de ""), e cobrem também os casos em que a
estrutura malformada faz o código levantar AttributeError/KeyError.
"""
import pytest

from comfyui_client import ComfyUIClient


# ---------------------------------------------------------------------------
# Helpers de workflow sintético
# ---------------------------------------------------------------------------
def _ref_frame_workflow():
    """Workflow de reference frame completo e bem-formado."""
    return {
        "1":  {"class_type": "LoadImage",     "inputs": {"image": "hero-op.png"}},
        "2":  {"class_type": "LoadImage",     "inputs": {"image": "hero-d.png"}},
        "3":  {"class_type": "LoadImage",     "inputs": {"image": "hero-latent.png"}},
        "10": {"class_type": "CLIPTextEncode", "inputs": {"text": "positive prompt"}},
        "11": {"class_type": "CLIPTextEncode", "inputs": {"text": "negative prompt"}},
        "20": {"class_type": "KSampler",
               "inputs": {"positive": ["10", 0], "negative": ["11", 0]}},
    }


def _spritesheet_workflow():
    """Workflow de spritesheet completo: 3 LoadImage de body + 1 reference frame."""
    return {
        "1":  {"class_type": "LoadImage",     "inputs": {"image": "body-op.png"}},
        "2":  {"class_type": "LoadImage",     "inputs": {"image": "body-d.png"}},
        "3":  {"class_type": "LoadImage",     "inputs": {"image": "body-latent.png"}},
        "4":  {"class_type": "LoadImage",     "inputs": {"image": "ReferenceFrame.png"}},
        "10": {"class_type": "CLIPTextEncode", "inputs": {"text": "positive prompt"}},
        "11": {"class_type": "CLIPTextEncode", "inputs": {"text": "negative prompt"}},
        "20": {"class_type": "KSampler",
               "inputs": {"positive": ["10", 0], "negative": ["11", 0]}},
    }


# ---------------------------------------------------------------------------
# _find_ref_frame_nodes — caminho feliz
# ---------------------------------------------------------------------------
def test_ref_frame_all_nodes_present():
    """Retorna (op, d, latent, text) corretos; o text é o CLIPTextEncode que
    NÃO é o negativo apontado pelo KSampler."""
    op, d, latent, text = ComfyUIClient._find_ref_frame_nodes(_ref_frame_workflow())
    assert (op, d, latent, text) == ("1", "2", "3", "10")


def test_ref_frame_accepts_underscore_filename_patterns():
    """Os padrões _op./_d./_latent. (underscore) também são reconhecidos."""
    wf = {
        "1": {"class_type": "LoadImage",     "inputs": {"image": "hero_op.png"}},
        "2": {"class_type": "LoadImage",     "inputs": {"image": "hero_d.png"}},
        "3": {"class_type": "LoadImage",     "inputs": {"image": "hero_latent.png"}},
        "9": {"class_type": "CLIPTextEncode", "inputs": {"text": "p"}},
        "8": {"class_type": "KSampler",       "inputs": {"negative": ["7", 0]}},
        "7": {"class_type": "CLIPTextEncode", "inputs": {"text": "n"}},
    }
    op, d, latent, text = ComfyUIClient._find_ref_frame_nodes(wf)
    assert (op, d, latent) == ("1", "2", "3")
    assert text == "9"   # "7" é o negativo


# ---------------------------------------------------------------------------
# _find_ref_frame_nodes — nó ausente / vazio (retorna "" — não levanta)
# ---------------------------------------------------------------------------
def test_ref_frame_missing_latent_returns_empty_string():
    """Sem o LoadImage de latent, node_latent volta "" (sem exceção)."""
    wf = _ref_frame_workflow()
    del wf["3"]
    op, d, latent, text = ComfyUIClient._find_ref_frame_nodes(wf)
    assert latent == ""
    assert (op, d, text) == ("1", "2", "10")


def test_ref_frame_empty_workflow_returns_all_empty():
    """Workflow vazio → todas as posições vazias, sem exceção."""
    assert ComfyUIClient._find_ref_frame_nodes({}) == ("", "", "", "")


def test_ref_frame_without_ksampler_picks_last_text_node():
    """Sem KSampler, neg_nid fica "" e qualquer CLIPTextEncode vira node_text —
    o último iterado vence (comportamento real documentado)."""
    wf = {
        "10": {"class_type": "CLIPTextEncode", "inputs": {"text": "a"}},
        "11": {"class_type": "CLIPTextEncode", "inputs": {"text": "b"}},
    }
    _, _, _, text = ComfyUIClient._find_ref_frame_nodes(wf)
    assert text == "11"


# ---------------------------------------------------------------------------
# _find_ref_frame_nodes — estrutura inesperada (comportamento real: levanta)
# ---------------------------------------------------------------------------
def test_ref_frame_non_dict_node_raises_attribute_error():
    """Um valor de nó que não é dict faz node.get() levantar AttributeError."""
    with pytest.raises(AttributeError):
        ComfyUIClient._find_ref_frame_nodes({"1": "não é um dict"})


def test_ref_frame_ksampler_without_inputs_raises_key_error():
    """KSampler sem a chave 'inputs' faz node['inputs'] levantar KeyError."""
    wf = {"20": {"class_type": "KSampler"}}
    with pytest.raises(KeyError):
        ComfyUIClient._find_ref_frame_nodes(wf)


# ---------------------------------------------------------------------------
# _find_spritesheet_nodes — caminho feliz
# ---------------------------------------------------------------------------
def test_spritesheet_all_nodes_present():
    """Retorna (ref, op, d, latent, text); o LoadImage sem padrão op/d/latent
    é identificado como o reference frame."""
    ref, op, d, latent, text = ComfyUIClient._find_spritesheet_nodes(_spritesheet_workflow())
    assert (ref, op, d, latent, text) == ("4", "1", "2", "3", "10")


# ---------------------------------------------------------------------------
# _find_spritesheet_nodes — ausência / vazio / estrutura inesperada
# ---------------------------------------------------------------------------
def test_spritesheet_missing_op_returns_empty_string():
    """Sem o LoadImage de op, node_op volta "" (sem exceção)."""
    wf = _spritesheet_workflow()
    del wf["1"]
    ref, op, d, latent, text = ComfyUIClient._find_spritesheet_nodes(wf)
    assert op == ""
    assert (ref, d, latent, text) == ("4", "2", "3", "10")


def test_spritesheet_empty_workflow_returns_all_empty():
    """Workflow vazio → as cinco posições vazias, sem exceção."""
    assert ComfyUIClient._find_spritesheet_nodes({}) == ("", "", "", "", "")


def test_spritesheet_multiple_unmatched_loadimages_last_wins_as_ref():
    """Vários LoadImage sem padrão op/d/latent: o último iterado vira node_ref."""
    wf = {
        "4": {"class_type": "LoadImage", "inputs": {"image": "ReferenceFrame.png"}},
        "5": {"class_type": "LoadImage", "inputs": {"image": "another_image.png"}},
    }
    ref, op, d, latent, text = ComfyUIClient._find_spritesheet_nodes(wf)
    assert ref == "5"
    assert (op, d, latent, text) == ("", "", "", "")


def test_spritesheet_non_dict_node_raises_attribute_error():
    """Estrutura inesperada (nó não-dict) levanta AttributeError."""
    with pytest.raises(AttributeError):
        ComfyUIClient._find_spritesheet_nodes({"1": ["unexpected", "list"]})
