"""
Testes da seleção de referência de background com anti-repetição
(ComfyUIClient._pick_bg_ref).

A validade dos arquivos é simulada via monkeypatch de _resolve_input_path, e a
contagem de referências via _BG_REF_COUNTS — nenhum arquivo real do projeto,
rede ou ComfyUI é usado. O cliente é criado sem __init__ (object.__new__) para
não disparar conexão; o estado _last_bg_ref é inicializado manualmente.
"""
import random

import pytest

import comfyui_client as cc
from comfyui_client import ComfyUIClient


@pytest.fixture
def client():
    c = object.__new__(ComfyUIClient)   # pula __init__ (evita rede/ComfyUI)
    c._last_bg_ref = {}
    return c


def _patch_validity(monkeypatch, valid_by_prefix: dict):
    """Torna válidos apenas os índices indicados por prefixo.
    valid_by_prefix: {"intermediary": {1, 2}, "far": {1, 2}, ...}"""
    def fake_resolve(name):
        for prefix, indices in valid_by_prefix.items():
            for i in indices:
                if f"{prefix}_{i}_" in name:
                    return object()
        return None
    monkeypatch.setattr(cc, "_resolve_input_path", fake_resolve)


# ---------------------------------------------------------------------------
# Anti-repetição
# ---------------------------------------------------------------------------
def test_two_refs_never_repeat_consecutively(client, monkeypatch):
    """Com 2 referências válidas, o mesmo índice nunca sai duas vezes seguidas
    (com count=2 isso vira alternância estrita) e ambos são usados."""
    _patch_validity(monkeypatch, {"intermediary": {1, 2}})
    picks = [
        client._pick_bg_ref("intermediary", has_noise=True, noise_suffix="nw")
        for _ in range(30)
    ]
    for a, b in zip(picks, picks[1:]):
        assert a != b
    assert set(picks) == {1, 2}


def test_three_refs_no_immediate_repeat_and_full_coverage(client, monkeypatch):
    """Com 3 referências, nunca repete o índice imediatamente anterior e,
    ao longo do tempo, todos os três são escolhidos."""
    random.seed(1234)   # torna a cobertura determinística
    monkeypatch.setitem(cc._BG_REF_COUNTS, "intermediary", 3)
    _patch_validity(monkeypatch, {"intermediary": {1, 2, 3}})
    picks = [
        client._pick_bg_ref("intermediary", has_noise=True, noise_suffix="nw")
        for _ in range(60)
    ]
    for a, b in zip(picks, picks[1:]):
        assert a != b
    assert set(picks) == {1, 2, 3}


def test_records_last_index(client, monkeypatch):
    """O índice retornado é memorizado por prefixo em _last_bg_ref."""
    _patch_validity(monkeypatch, {"intermediary": {1, 2}})
    idx = client._pick_bg_ref("intermediary", has_noise=True, noise_suffix="nw")
    assert client._last_bg_ref["intermediary"] == idx


def test_interleaved_prefixes_keep_independent_memory(client, monkeypatch):
    """Alternar chamadas de prefixos diferentes não faz nenhum deles repetir:
    a memória anti-repetição é por prefixo."""
    _patch_validity(monkeypatch, {"intermediary": {1, 2}, "far": {1, 2}})
    inter, far = [], []
    for _ in range(20):
        inter.append(client._pick_bg_ref("intermediary", has_noise=True, noise_suffix="nw"))
        far.append(client._pick_bg_ref("far"))
    for seq in (inter, far):
        for a, b in zip(seq, seq[1:]):
            assert a != b


# ---------------------------------------------------------------------------
# Validação de arquivos / fallback
# ---------------------------------------------------------------------------
def test_invalid_index_is_excluded(client, monkeypatch):
    """Se só um índice tem arquivos válidos, ele é sempre escolhido
    (mesmo que isso implique repetição, pois não há alternativa)."""
    _patch_validity(monkeypatch, {"intermediary": {1}})   # índice 2 inválido
    picks = [
        client._pick_bg_ref("intermediary", has_noise=True, noise_suffix="nw")
        for _ in range(10)
    ]
    assert picks == [1] * 10


def test_all_invalid_falls_back_to_one(client, monkeypatch):
    """Sem nenhuma referência válida, retorna 1 (fallback), sem exceção."""
    _patch_validity(monkeypatch, {"intermediary": set()})
    assert client._pick_bg_ref("intermediary", has_noise=True, noise_suffix="nw") == 1


def test_single_reference_count_always_returns_one(client, monkeypatch):
    """Com count=1, retorna sempre 1 (não há como alternar)."""
    monkeypatch.setitem(cc._BG_REF_COUNTS, "far", 1)
    _patch_validity(monkeypatch, {"far": {1}})
    picks = [client._pick_bg_ref("far") for _ in range(5)]
    assert picks == [1] * 5


def test_missing_noise_excludes_index_only_when_noise_required(client, monkeypatch):
    """Um índice com depth válido mas noise ausente é excluído quando
    has_noise=True; com has_noise=False ele volta a ser elegível."""
    def fake_resolve(name):
        if "_d." in name:                 # todos os depth existem
            return object()
        if "intermediary_1_nw" in name:   # apenas o noise do índice 1 existe
            return object()
        return None
    monkeypatch.setattr(cc, "_resolve_input_path", fake_resolve)

    # Com noise exigido, o índice 2 (sem noise) é descartado → sempre 1.
    with_noise = [
        client._pick_bg_ref("intermediary", has_noise=True, noise_suffix="nw")
        for _ in range(8)
    ]
    assert with_noise == [1] * 8

    # Sem exigir noise, ambos voltam a ser válidos → alternância (sem repetição).
    client._last_bg_ref.clear()
    without_noise = [
        client._pick_bg_ref("intermediary", has_noise=False)
        for _ in range(8)
    ]
    for a, b in zip(without_noise, without_noise[1:]):
        assert a != b
    assert set(without_noise) == {1, 2}
