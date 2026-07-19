import json as _json
from pathlib import Path
from .supabase_client import get_client
from .uploader import upload_image


def save_full_phase(
    biome: str,
    enemy_data: dict,
    reference_path: str,
    spritesheet_path: str,
    prompt_char: dict,
    bg_paths: dict,
    prompts_bg: dict,
    objective: dict | None = None,
    intro_speech: str = "",
) -> str:
    """
    Atomically create a full phase record in Supabase.

    Parameters
    ----------
    biome           : biome name (e.g. "forest")
    enemy_data      : dict with keys name, movement_type, body_type
    reference_path  : local path to the reference PNG
    spritesheet_path: local path to the spritesheet PNG
    prompt_char     : dict with keys prompt, ref_negative_prompt,
                      sheet_negative_prompt, ref_seed, sheet_seed, provider,
                      body_type, movement_type
    bg_paths        : {"far": path, "mid": path, "intermediary": path, "near": path}
    prompts_bg      : {"far": {prompt, negative_prompt, seed, provider}, ...}

    Returns
    -------
    phase_id : str
    """
    from datetime import datetime

    # ── 1. Validate local files ──────────────────────────────────────────
    paths_to_check = {
        "reference":        reference_path,
        "spritesheet":      spritesheet_path,
        "bg_far":           bg_paths["far"],
        "bg_mid":           bg_paths["mid"],
        "bg_intermediary":  bg_paths["intermediary"],
        "bg_near":          bg_paths["near"],
    }
    for label, p in paths_to_check.items():
        if not Path(p).exists():
            raise FileNotFoundError(f"[save_full_phase] Arquivo não encontrado ({label}): {p}")

    print(f"[Supabase] Todos os arquivos locais validados para bioma '{biome}'")

    # ── 2. Insert phase record (get real phase_id) ───────────────────────
    client    = get_client()
    timestamp = datetime.now().strftime("%d/%m %H:%M")
    name      = f"{biome.upper()} — {timestamp}"

    phase_result = client.table("phases").insert({
        "biome": biome,
        "name":  name,
    }).execute()
    phase_id = phase_result.data[0]["id"]
    print(f"[Supabase] Fase criada: {phase_id} — {name}")

    # ── 3. Upload + remaining inserts (rollback on any failure) ──────────
    try:
        # Uploads
        print(f"[Supabase] Fazendo upload: reference...")
        ref_url = upload_image(reference_path, f"characters/{phase_id}_reference.png")

        print(f"[Supabase] Fazendo upload: spritesheet...")
        sheet_url = upload_image(spritesheet_path, f"characters/{phase_id}_spritesheet.png")

        print(f"[Supabase] Fazendo upload: bg_far...")
        far_url = upload_image(bg_paths["far"], f"backgrounds/{phase_id}_bg_far.png")

        print(f"[Supabase] Fazendo upload: bg_mid...")
        mid_url = upload_image(bg_paths["mid"], f"backgrounds/{phase_id}_bg_mid.png")

        print(f"[Supabase] Fazendo upload: bg_intermediary...")
        inter_url = upload_image(bg_paths["intermediary"], f"backgrounds/{phase_id}_bg_intermediary.png")

        print(f"[Supabase] Fazendo upload: bg_near...")
        near_url = upload_image(bg_paths["near"], f"backgrounds/{phase_id}_bg_near.png")

        print(f"[Supabase] Todos os uploads concluídos")

        # DB: enemy_types
        et_result = client.table("enemy_types").insert({
            "phase_id":      phase_id,
            "name":          enemy_data.get("name", "enemy"),
            "movement_type": enemy_data.get("movement_type", "normal"),
            "body_type":     enemy_data.get("body_type", "balanced"),
        }).execute()
        enemy_type_id = et_result.data[0]["id"]
        print(f"[Supabase] Enemy type criado: {enemy_type_id} — {enemy_data.get('name')} "
              f"({enemy_data.get('body_type')}/{enemy_data.get('movement_type')})")

        # DB: sprites — reference
        client.table("sprites").insert({
            "enemy_type_id":   enemy_type_id,
            "type":            "reference",
            "image_url":       ref_url,
            "prompt":          prompt_char.get("prompt"),
            "negative_prompt": prompt_char.get("ref_negative_prompt"),
            "seed":            prompt_char.get("ref_seed"),
            "llm_provider":    prompt_char.get("provider"),
        }).execute()
        print(f"[Supabase] Sprite reference salvo")

        # DB: sprites — spritesheet
        sheet_result = client.table("sprites").insert({
            "enemy_type_id":   enemy_type_id,
            "type":            "spritesheet",
            "image_url":       sheet_url,
            "prompt":          prompt_char.get("prompt"),
            "negative_prompt": prompt_char.get("sheet_negative_prompt"),
            "seed":            prompt_char.get("sheet_seed"),
            "llm_provider":    prompt_char.get("provider"),
        }).execute()
        sprite_id = sheet_result.data[0]["id"]
        print(f"[Supabase] Sprite spritesheet salvo: {sprite_id}")

        # DB: phase_enemies
        client.table("phase_enemies").insert({
            "phase_id":      phase_id,
            "enemy_type_id": enemy_type_id,
        }).execute()
        print(f"[Supabase] phase_enemies vinculado")

        # DB: background_layers — far / mid / intermediary / near
        layer_urls = {"far": far_url, "mid": mid_url, "intermediary": inter_url, "near": near_url}
        for layer in ("far", "mid", "intermediary", "near"):
            p = prompts_bg[layer]
            client.table("background_layers").insert({
                "phase_id":        phase_id,
                "layer":           layer,
                "image_url":       layer_urls[layer],
                "prompt":          p.get("prompt"),
                "negative_prompt": p.get("negative_prompt"),
                "seed":            p.get("seed"),
                "llm_provider":    p.get("provider"),
            }).execute()
            print(f"[Supabase] Background layer '{layer}' salvo")

    except Exception as upload_err:
        # Rollback: deleting the phase cascades to enemy_types, sprites,
        # background_layers, and phase_enemies via ON DELETE CASCADE.
        # Requires the schema_hardening migration to have been applied.
        print(f"[Supabase] ERRO ({upload_err}) — revertendo fase {phase_id}...")
        try:
            client.table("phases").delete().eq("id", phase_id).execute()
            print(f"[Supabase] Fase {phase_id} e registros relacionados removidos (rollback)")
        except Exception as rb_err:
            print(f"[Supabase] Falha no rollback: {rb_err}")
        raise

    # Save objective + intro_speech (non-fatal: columns may not exist in older DB schemas)
    update_data: dict = {}
    if objective:
        update_data["objective"] = _json.dumps(objective, ensure_ascii=False)
    if intro_speech:
        update_data["intro_speech"] = intro_speech
    if update_data:
        try:
            client.table("phases").update(update_data).eq("id", phase_id).execute()
            parts = []
            if "objective" in update_data:
                parts.append(f"objetivo={objective['type']}")
            if "intro_speech" in update_data:
                parts.append("intro_speech=ok")
            print(f"[Supabase] Extras salvos: {', '.join(parts)}")
        except Exception as extras_err:  # non-fatal — extras columns may not exist in older schemas
            print(f"[Supabase] Aviso: falha ao salvar extras (não crítico): {extras_err}")

    print(f"[Supabase] save_full_phase concluído — phase_id: {phase_id}")
    return phase_id
