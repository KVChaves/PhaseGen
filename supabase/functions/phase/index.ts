import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

Deno.serve(async (req) => {
  try {
    const url      = new URL(req.url);
    const phase_id = url.searchParams.get("id");

    if (!phase_id) {
      return new Response(JSON.stringify({ error: "id é obrigatório" }), {
        status: 400,
        headers: { "Content-Type": "application/json" },
      });
    }

    // Reject anything that isn't a valid UUID before hitting the database.
    // The Supabase client already parameterises .eq() queries, so this is a
    // belt-and-suspenders guard — it also keeps DB logs clean.
    const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
    if (!UUID_RE.test(phase_id)) {
      return new Response(JSON.stringify({ error: "id inválido" }), {
        status: 400,
        headers: { "Content-Type": "application/json" },
      });
    }

    const supabase = createClient(
      Deno.env.get("SUPABASE_URL")!,
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!
    );

    // Fase
    const { data: phase, error: phaseErr } = await supabase
      .from("phases")
      .select("*")
      .eq("id", phase_id)
      .single();

    if (phaseErr) throw phaseErr;
    if (!phase) {
      return new Response(JSON.stringify({ error: "Fase não encontrada" }), {
        status: 404,
        headers: { "Content-Type": "application/json" },
      });
    }

    // Background layers
    const { data: layers, error: layersErr } = await supabase
      .from("background_layers")
      .select("layer, image_url, prompt")
      .eq("phase_id", phase_id)
      .order("layer");

    if (layersErr) throw layersErr;

    // Enemy type
    const { data: enemies, error: enemyErr } = await supabase
      .from("enemy_types")
      .select("*")
      .eq("phase_id", phase_id)
      .limit(1);

    if (enemyErr) throw enemyErr;
    const enemy = enemies?.[0] ?? null;

    // Spritesheet + reference
    let spritesheet = null;
    let reference   = null;
    if (enemy) {
      const { data: sprites, error: spritesErr } = await supabase
        .from("sprites")
        .select("*")
        .eq("enemy_type_id", enemy.id)
        .eq("type", "spritesheet")
        .limit(1);

      if (spritesErr) throw spritesErr;
      spritesheet = sprites?.[0] ?? null;

      const { data: refSprites, error: refErr } = await supabase
        .from("sprites")
        .select("*")
        .eq("enemy_type_id", enemy.id)
        .eq("type", "reference")
        .limit(1);

      if (refErr) throw refErr;
      reference = refSprites?.[0] ?? null;
    }

    return new Response(
      JSON.stringify({
        phase,
        layers:      layers ?? [],
        enemy,
        spritesheet,
        reference,
      }),
      { headers: { "Content-Type": "application/json" } }
    );
  } catch (e) {
    // Log internally but never return raw DB error details to callers.
    console.error("[phase] Internal error:", e);
    return new Response(JSON.stringify({ error: "Erro interno do servidor" }), {
      status: 500,
      headers: { "Content-Type": "application/json" },
    });
  }
});