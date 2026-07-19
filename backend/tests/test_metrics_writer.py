"""
Testes de metrics_writer.py: escrita atômica, leitura resiliente e
normalização de nomes de provider.

Usa tmp_path do pytest para o arquivo de métricas — NUNCA o metrics.json real
do projeto (METRICS_DIR/METRICS_FILE são patcheados para o diretório temporário).
Sem rede, sem GPU.
"""
import json
from unittest import mock

import pytest

import metrics_writer as mw


@pytest.fixture
def metrics_env(tmp_path):
    """Redireciona METRICS_DIR/METRICS_FILE para tmp_path. Devolve (mw, arquivo)."""
    mfile = tmp_path / "metrics.json"
    with mock.patch.object(mw, "METRICS_DIR", tmp_path), \
         mock.patch.object(mw, "METRICS_FILE", mfile):
        yield mw, mfile


# ---------------------------------------------------------------------------
# Normalização de nomes de provider
# ---------------------------------------------------------------------------
@pytest.mark.parametrize(
    "raw, expected",
    [
        ("GroqProvider",       "groq"),
        ("GeminiProvider",     "gemini"),
        ("OpenRouterProvider", "openrouter"),
    ],
)
def test_normalize_known_providers(raw, expected):
    """Cada nome de classe de provider conhecido vira sua chave simplificada."""
    assert mw._normalize(raw) == expected


def test_normalize_is_idempotent_on_already_normalized():
    """Uma chave já normalizada permanece inalterada."""
    assert mw._normalize("groq") == "groq"


def test_normalize_covers_all_provider_stats_keys():
    """Os três providers conhecidos do sistema normalizam para as chaves
    presentes em provider_stats do registro em branco."""
    blank_keys = set(mw._blank()["provider_stats"].keys())
    normalized = {mw._normalize(n) for n in ("GroqProvider", "GeminiProvider", "OpenRouterProvider")}
    assert normalized == blank_keys


# ---------------------------------------------------------------------------
# Escrita atômica
# ---------------------------------------------------------------------------
def test_write_persists_data(metrics_env):
    """_write grava os dados corretamente e sem deixar arquivo .tmp para trás."""
    writer, mfile = metrics_env
    data = writer._blank()
    data["total_cycles"] = 7
    writer._write(data)

    assert mfile.exists()
    with open(mfile, encoding="utf-8") as fh:
        on_disk = json.load(fh)
    assert on_disk["total_cycles"] == 7
    # O arquivo intermediário .tmp não deve sobrar após o replace.
    assert not mfile.with_suffix(".tmp").exists()


def test_record_cycle_persists_and_normalizes(metrics_env):
    """record_cycle acumula contadores e normaliza os providers dos eventos."""
    writer, _ = metrics_env
    writer.record_cycle(
        biome="forest",
        body_type="heavy",
        elapsed_seconds=10.0,
        provider_events=[
            {"provider": "GroqProvider",   "success": True},
            {"provider": "GeminiProvider", "success": False},
        ],
        retries=2,
    )
    data = writer.load()
    assert data["total_cycles"] == 1
    assert data["avg_generation_time_seconds"] == 10.0
    assert data["biome_distribution"]["forest"] == 1
    assert data["body_type_distribution"]["heavy"] == 1
    assert data["provider_stats"]["groq"]["success"] == 1
    assert data["provider_stats"]["gemini"]["failure"] == 1
    assert data["total_retries"] == 2


def test_reset_metrics_zeroes_counters(metrics_env):
    """reset_metrics zera todos os contadores."""
    writer, _ = metrics_env
    writer.record_cycle("forest", "heavy", 10.0, [], 3)
    writer.reset_metrics()
    data = writer.load()
    assert data["total_cycles"] == 0
    assert data["total_retries"] == 0


# ---------------------------------------------------------------------------
# Leitura resiliente
# ---------------------------------------------------------------------------
def test_load_missing_file_returns_default(metrics_env):
    """Arquivo ausente → estrutura default, sem exceção (e o arquivo é criado)."""
    writer, mfile = metrics_env
    assert not mfile.exists()
    data = writer.load()
    assert data["total_cycles"] == 0
    assert set(data.keys()) == set(writer._blank().keys())
    assert mfile.exists()   # _load grava o branco ao detectar ausência


def test_load_corrupted_file_returns_default_without_raising(metrics_env):
    """JSON corrompido → estrutura default, sem propagar exceção."""
    writer, mfile = metrics_env
    mfile.write_text("{ isto não é json válido", encoding="utf-8")
    data = writer.load()   # não deve levantar
    assert data == writer._blank()


def test_load_backfills_missing_keys(metrics_env):
    """Um arquivo antigo sem todas as chaves é completado por _backfill."""
    writer, mfile = metrics_env
    mfile.write_text(json.dumps({"total_cycles": 5}), encoding="utf-8")
    data = writer.load()
    assert data["total_cycles"] == 5
    # Chaves ausentes preenchidas a partir do template em branco.
    assert data["provider_stats"]["groq"] == {"success": 0, "failure": 0}
    assert "biome_distribution" in data
    assert data["total_retries"] == 0
