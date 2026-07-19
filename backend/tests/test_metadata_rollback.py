"""
Testes de rollback de save_full_phase (storage/metadata_writer.py).

O cliente Supabase e a função upload_image são totalmente mockados — nenhuma
conexão real ao Supabase nem upload de verdade. Os arquivos locais exigidos
pela validação inicial são criados em tmp_path (a validação roda antes de
qualquer chamada ao Supabase).

Contrato verificado: ao falhar em qualquer ponto APÓS a criação do registro
de phase (upload, insert de enemy_types, insert de sprites, ...), o método
faz rollback deletando a phase exatamente uma vez com o phase_id correto e
re-levanta a exceção. No caminho de sucesso, nenhum rollback ocorre.
"""
from unittest import mock

import pytest

from storage import metadata_writer as mw

PHASE_ID = "PHASE-1"


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
def _make_supabase_mock():
    """Cliente Supabase falso com tabelas encadeáveis. Retorna (client, tables)."""
    tables = {
        name: mock.MagicMock(name=f"table[{name}]")
        for name in ("phases", "enemy_types", "sprites", "phase_enemies", "background_layers")
    }
    # Retornos de sucesso padrão (id real onde o código lê .data[0]["id"]).
    tables["phases"].insert.return_value.execute.return_value.data = [{"id": PHASE_ID}]
    tables["enemy_types"].insert.return_value.execute.return_value.data = [{"id": "ET-1"}]
    tables["sprites"].insert.return_value.execute.return_value.data = [{"id": "SP-1"}]

    client = mock.MagicMock(name="supabase_client")
    client.table.side_effect = lambda name: tables[name]
    return client, tables


def _make_args(tmp_path):
    """Argumentos válidos de save_full_phase, com os 6 arquivos locais existentes."""
    files = {}
    for nm in ("ref", "sheet", "far", "mid", "inter", "near"):
        p = tmp_path / f"{nm}.png"
        p.write_bytes(b"\x89PNG fake")
        files[nm] = str(p)
    return dict(
        biome="forest",
        enemy_data={"name": "Goblin", "movement_type": "normal", "body_type": "balanced"},
        reference_path=files["ref"],
        spritesheet_path=files["sheet"],
        prompt_char={
            "prompt": "a goblin", "ref_negative_prompt": "rn",
            "sheet_negative_prompt": "sn", "ref_seed": 1, "sheet_seed": 2,
            "provider": "GroqProvider",
        },
        bg_paths={"far": files["far"], "mid": files["mid"],
                  "intermediary": files["inter"], "near": files["near"]},
        prompts_bg={
            layer: {"prompt": "p", "negative_prompt": "n", "seed": 1, "provider": "GroqProvider"}
            for layer in ("far", "mid", "intermediary", "near")
        },
    )


def _assert_rolled_back_once(tables):
    """Confirma exatamente um rollback (delete da phase) com o phase_id correto."""
    tables["phases"].delete.assert_called_once_with()
    tables["phases"].delete.return_value.eq.assert_called_once_with("id", PHASE_ID)
    tables["phases"].delete.return_value.eq.return_value.execute.assert_called_once_with()


# ---------------------------------------------------------------------------
# Caminho de sucesso — nenhum rollback
# ---------------------------------------------------------------------------
def test_success_path_does_not_roll_back(tmp_path):
    """Tudo OK: retorna phase_id, faz os 6 uploads e NÃO chama rollback."""
    client, tables = _make_supabase_mock()
    args = _make_args(tmp_path)
    with mock.patch.object(mw, "get_client", return_value=client), \
         mock.patch.object(mw, "upload_image", return_value="http://x/img.png") as up:
        result = mw.save_full_phase(**args)
    assert result == PHASE_ID
    assert up.call_count == 6
    tables["phases"].delete.assert_not_called()


# ---------------------------------------------------------------------------
# Falhas após criar a phase — rollback exatamente uma vez
# ---------------------------------------------------------------------------
def test_rollback_on_upload_failure(tmp_path):
    """Falha durante upload de imagem → rollback uma vez, exceção re-levantada."""
    client, tables = _make_supabase_mock()
    args = _make_args(tmp_path)
    with mock.patch.object(mw, "get_client", return_value=client), \
         mock.patch.object(mw, "upload_image", side_effect=RuntimeError("upload boom")):
        with pytest.raises(RuntimeError, match="upload boom"):
            mw.save_full_phase(**args)
    _assert_rolled_back_once(tables)


def test_rollback_on_enemy_types_insert_failure(tmp_path):
    """Falha no insert de enemy_types → rollback uma vez."""
    client, tables = _make_supabase_mock()
    tables["enemy_types"].insert.return_value.execute.side_effect = RuntimeError("et boom")
    args = _make_args(tmp_path)
    with mock.patch.object(mw, "get_client", return_value=client), \
         mock.patch.object(mw, "upload_image", return_value="http://x/img.png"):
        with pytest.raises(RuntimeError, match="et boom"):
            mw.save_full_phase(**args)
    _assert_rolled_back_once(tables)


def test_rollback_on_sprites_insert_failure(tmp_path):
    """Falha no insert de sprites → rollback uma vez."""
    client, tables = _make_supabase_mock()
    tables["sprites"].insert.return_value.execute.side_effect = RuntimeError("sprite boom")
    args = _make_args(tmp_path)
    with mock.patch.object(mw, "get_client", return_value=client), \
         mock.patch.object(mw, "upload_image", return_value="http://x/img.png"):
        with pytest.raises(RuntimeError, match="sprite boom"):
            mw.save_full_phase(**args)
    _assert_rolled_back_once(tables)


def test_rollback_on_background_layer_insert_failure(tmp_path):
    """Falha no insert de background_layers (etapa tardia) → rollback uma vez."""
    client, tables = _make_supabase_mock()
    tables["background_layers"].insert.return_value.execute.side_effect = RuntimeError("bg boom")
    args = _make_args(tmp_path)
    with mock.patch.object(mw, "get_client", return_value=client), \
         mock.patch.object(mw, "upload_image", return_value="http://x/img.png"):
        with pytest.raises(RuntimeError, match="bg boom"):
            mw.save_full_phase(**args)
    _assert_rolled_back_once(tables)


def test_rollback_uses_correct_phase_id(tmp_path):
    """O delete de rollback usa o id retornado pelo insert da phase."""
    client, tables = _make_supabase_mock()
    tables["phases"].insert.return_value.execute.return_value.data = [{"id": "OUTRO-ID"}]
    tables["enemy_types"].insert.return_value.execute.side_effect = RuntimeError("boom")
    args = _make_args(tmp_path)
    with mock.patch.object(mw, "get_client", return_value=client), \
         mock.patch.object(mw, "upload_image", return_value="http://x/img.png"):
        with pytest.raises(RuntimeError):
            mw.save_full_phase(**args)
    tables["phases"].delete.return_value.eq.assert_called_once_with("id", "OUTRO-ID")


# ---------------------------------------------------------------------------
# Falha de validação local — ocorre ANTES da phase existir (sem rollback)
# ---------------------------------------------------------------------------
def test_missing_local_file_fails_before_any_supabase_call(tmp_path):
    """Arquivo local ausente levanta FileNotFoundError antes de criar a phase —
    nenhuma chamada ao Supabase e nenhum rollback."""
    client, tables = _make_supabase_mock()
    args = _make_args(tmp_path)
    args["bg_paths"]["far"] = str(tmp_path / "inexistente.png")
    with mock.patch.object(mw, "get_client", return_value=client), \
         mock.patch.object(mw, "upload_image", return_value="http://x/img.png"):
        with pytest.raises(FileNotFoundError):
            mw.save_full_phase(**args)
    client.table.assert_not_called()
    tables["phases"].delete.assert_not_called()
