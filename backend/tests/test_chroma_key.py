"""
Testes unitários para src/chroma_key.py (versão NumPy de produção).

Foco no algoritmo de auto-threshold (apply_chroma_key_auto):
  - convergência do threshold dentro do intervalo-alvo (subindo e descendo)
  - comportamento com imagens sintéticas de cor uniforme
  - preservação dos pixels do personagem

Todas as imagens são sintéticas (Pillow/NumPy) gravadas em tmp_path.
Nenhuma dependência de GPU, rede ou arquivos reais do projeto.

O módulo src/chroma_key.py é carregado por caminho explícito via importlib
para não colidir com o homônimo backend/chroma_key.py (script CLI legado).
"""
import importlib.util
from pathlib import Path

import numpy as np
import pytest
from PIL import Image

# --- Carrega especificamente src/chroma_key.py (evita o backend/chroma_key.py) ---
_SRC_FILE = Path(__file__).resolve().parents[1] / "src" / "chroma_key.py"
_spec = importlib.util.spec_from_file_location("chroma_key_src", _SRC_FILE)
chroma_key = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(chroma_key)


GREEN = (0, 255, 0)  # cor-chave usada na maioria dos testes


# ---------------------------------------------------------------------------
# Helpers de imagem sintética
# ---------------------------------------------------------------------------
def _save_rgba(arr: np.ndarray, path: Path) -> str:
    Image.fromarray(arr.astype(np.uint8), "RGBA").save(str(path))
    return str(path)


def _uniform(size: int, rgb) -> np.ndarray:
    arr = np.zeros((size, size, 4), dtype=np.uint8)
    arr[:, :, 0] = rgb[0]
    arr[:, :, 1] = rgb[1]
    arr[:, :, 2] = rgb[2]
    arr[:, :, 3] = 255
    return arr


def _green_gradient(size: int = 100) -> np.ndarray:
    """
    Imagem onde a coluna x tem verde = 255 - x (vermelho/azul = 0).
    A distância Chebyshev de cada pixel à cor-chave (0,255,0) é exatamente x,
    então, num threshold inteiro T, as colunas 0..T são removidas →
    removal_pct = (T + 1) %  (com size=100, 100 px por coluna em 10000 total).
    Pontos de amostragem ficam na coluna 0 (verde=255) → cor-chave = (0,255,0).
    """
    arr = np.zeros((size, size, 4), dtype=np.uint8)
    xs = np.arange(size, dtype=np.uint8)
    arr[:, :, 1] = (255 - xs)[None, :]
    arr[:, :, 3] = 255
    return arr


# Pontos de amostragem na coluna 0 (onde verde = 255) → cor-chave (0,255,0).
_KEY_POINTS = [(0, 0), (0, 25), (0, 50), (0, 75), (0, 99)]


def _read_rgba(path: str) -> np.ndarray:
    return np.array(Image.open(path).convert("RGBA"))


# ---------------------------------------------------------------------------
# _sample_key_color
# ---------------------------------------------------------------------------
def test_sample_key_color_averages_points():
    arr = np.zeros((10, 10, 4), dtype=np.uint8)
    arr[2, 2] = [100, 150, 200, 255]   # data[y, x] → ponto (x=2, y=2)
    arr[5, 5] = [200, 250, 40, 255]    # ponto (x=5, y=5)
    kc = chroma_key._sample_key_color(arr, [(2, 2), (5, 5)])
    assert kc == (150, 200, 120)


def test_sample_key_color_skips_out_of_bounds():
    arr = np.zeros((10, 10, 4), dtype=np.uint8)
    arr[2, 2] = [100, 150, 200, 255]
    kc = chroma_key._sample_key_color(arr, [(2, 2), (999, 999)])
    assert kc == (100, 150, 200)


def test_sample_key_color_all_out_of_bounds_returns_default_green():
    arr = np.zeros((10, 10, 4), dtype=np.uint8)
    kc = chroma_key._sample_key_color(arr, [(999, 999), (-1, -1)])
    assert kc == (0, 255, 0)


# ---------------------------------------------------------------------------
# Auto-threshold — convergência dentro do intervalo-alvo
# ---------------------------------------------------------------------------
def test_auto_threshold_converges_increasing(tmp_path):
    path = _save_rgba(_green_gradient(), tmp_path / "grad.png")
    out_path, final_thr, pct = chroma_key.apply_chroma_key_auto(
        path, _KEY_POINTS, threshold=10.0, target_min=20.0, target_max=22.0,
    )
    # removal_pct = (T + 1); para cair em [20, 22] o threshold sobe de 10 → 19.
    assert 20.0 <= pct <= 22.0
    assert final_thr == 19.0
    assert Path(out_path).exists()


def test_auto_threshold_converges_decreasing(tmp_path):
    path = _save_rgba(_green_gradient(), tmp_path / "grad.png")
    out_path, final_thr, pct = chroma_key.apply_chroma_key_auto(
        path, _KEY_POINTS, threshold=50.0, target_min=20.0, target_max=22.0,
    )
    # Começa em 51% (>22) e desce até 22% (threshold 21).
    assert 20.0 <= pct <= 22.0
    assert final_thr == 21.0


def test_auto_threshold_no_target_does_single_pass(tmp_path):
    # Sem alvo, não há ajuste: o threshold inicial é mantido.
    path = _save_rgba(_uniform(64, GREEN), tmp_path / "uni.png")
    _, final_thr, pct = chroma_key.apply_chroma_key_auto(
        path, _KEY_POINTS, threshold=30.0,
    )
    assert final_thr == 30.0
    assert pct == 100.0  # imagem inteira é a cor-chave


# ---------------------------------------------------------------------------
# Cor uniforme
# ---------------------------------------------------------------------------
def test_uniform_keycolor_image_fully_removed(tmp_path):
    path = _save_rgba(_uniform(40, GREEN), tmp_path / "uni.png")
    out_path, _, pct = chroma_key.apply_chroma_key_auto(path, _KEY_POINTS, 30.0)
    assert pct == 100.0
    out = _read_rgba(out_path)
    assert np.all(out[:, :, 3] == 0)  # alpha zerado em toda a imagem


def test_uniform_keycolor_cannot_satisfy_low_target_stops_safely(tmp_path):
    # Cor uniforme → 100% removido em qualquer threshold. Com target_max baixo,
    # o threshold desce até 0 e o loop encerra sem laço infinito.
    path = _save_rgba(_uniform(40, GREEN), tmp_path / "uni.png")
    _, final_thr, pct = chroma_key.apply_chroma_key_auto(
        path, _KEY_POINTS, threshold=20.0, target_min=10.0, target_max=50.0,
    )
    assert final_thr == 0.0
    assert pct == 100.0


def test_uniform_image_samples_its_own_color(tmp_path):
    # A cor-chave é amostrada da própria imagem: numa imagem uniforme, os
    # pontos de amostra pegam a cor presente, então ela é 100% removida —
    # independentemente de qual seja a cor (aqui, magenta em vez de verde).
    path = _save_rgba(_uniform(40, (255, 0, 255)), tmp_path / "mag.png")
    out_path, _, pct = chroma_key.apply_chroma_key_auto(path, _KEY_POINTS, 30.0)
    assert pct == 100.0
    out = _read_rgba(out_path)
    assert np.all(out[:, :, 3] == 0)


# ---------------------------------------------------------------------------
# Preservação dos pixels do personagem
# ---------------------------------------------------------------------------
def _scene_with_character(size: int = 80):
    """Fundo verde com um bloco central magenta (o 'personagem')."""
    arr = _uniform(size, GREEN)
    lo, hi = size // 4, 3 * size // 4
    arr[lo:hi, lo:hi, 0] = 255   # bloco magenta (255, 0, 255)
    arr[lo:hi, lo:hi, 1] = 0
    arr[lo:hi, lo:hi, 2] = 255
    return arr, (lo, hi)


def test_character_pixels_preserved_auto(tmp_path):
    arr, (lo, hi) = _scene_with_character()
    path = _save_rgba(arr, tmp_path / "scene.png")
    out_path, _, _ = chroma_key.apply_chroma_key_auto(path, _KEY_POINTS, 30.0)
    out = _read_rgba(out_path)

    char = out[lo:hi, lo:hi]
    assert np.all(char[:, :, 3] == 255)         # personagem totalmente opaco
    assert np.all(char[:, :, 0] == 255)         # cor preservada (R)
    assert np.all(char[:, :, 2] == 255)         # cor preservada (B)

    # Cantos (fundo verde) removidos.
    assert out[0, 0, 3] == 0
    assert out[-1, -1, 3] == 0


def test_character_pixels_preserved_simple_apply(tmp_path):
    arr, (lo, hi) = _scene_with_character()
    path = _save_rgba(arr, tmp_path / "scene.png")
    out_path = chroma_key.apply_chroma_key(path, _KEY_POINTS, threshold=30.0)
    out = _read_rgba(out_path)
    assert np.all(out[lo:hi, lo:hi, 3] == 255)  # personagem preservado
    assert out[0, 0, 3] == 0                     # fundo removido


# ---------------------------------------------------------------------------
# composite_over_base
# ---------------------------------------------------------------------------
def test_composite_over_base_matches_base_size(tmp_path):
    fg = _save_rgba(_uniform(50, (255, 0, 255)), tmp_path / "fg.png")
    base = _save_rgba(_uniform(100, (255, 255, 255)), tmp_path / "base.png")
    out = tmp_path / "out.png"
    result = chroma_key.composite_over_base(fg, base, str(out))
    assert Path(result).exists()
    assert Image.open(result).size == (100, 100)  # redimensiona fg p/ base


def test_composite_preserves_opaque_foreground(tmp_path):
    # fg totalmente opaco deve cobrir a base no mesmo tamanho.
    fg = _save_rgba(_uniform(60, (10, 20, 30)), tmp_path / "fg.png")
    base = _save_rgba(_uniform(60, (200, 200, 200)), tmp_path / "base.png")
    out = tmp_path / "out.png"
    chroma_key.composite_over_base(fg, base, str(out))
    res = _read_rgba(str(out))
    assert res[30, 30, 0] == 10
    assert res[30, 30, 1] == 20
    assert res[30, 30, 2] == 30
