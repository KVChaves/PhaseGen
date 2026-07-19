-- =========================================================================
-- Migration: Initial schema (PhaseGen)
--
CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- ─────────────────────────────────────────────────────────────────────────
-- phases — fase gerada (raiz da hierarquia)
-- ─────────────────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS public.phases (
  id           uuid        NOT NULL DEFAULT gen_random_uuid(),
  biome        text        NOT NULL,
  created_at   timestamptz DEFAULT now(),
  name         text,
  objective    jsonb,
  intro_speech text,
  CONSTRAINT phases_pkey PRIMARY KEY (id),
  CONSTRAINT phases_biome_check CHECK (biome IN (
    'snow', 'desert', 'forest', 'jungle', 'swamp', 'cave', 'crystal',
    'volcanic', 'graveyard', 'ruins', 'mechanical', 'corrupted'
  ))
);

-- ─────────────────────────────────────────────────────────────────────────
-- enemy_types — tipos de inimigo de uma fase
-- ─────────────────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS public.enemy_types (
  id            uuid        NOT NULL DEFAULT gen_random_uuid(),
  phase_id      uuid        NOT NULL,
  name          text        NOT NULL,
  created_at    timestamptz DEFAULT now(),
  movement_type text        NOT NULL DEFAULT 'normal',
  body_type     text        NOT NULL DEFAULT 'balanced',
  CONSTRAINT enemy_types_pkey PRIMARY KEY (id),
  CONSTRAINT enemy_types_phase_id_fkey
    FOREIGN KEY (phase_id) REFERENCES public.phases(id) ON DELETE CASCADE,
  CONSTRAINT enemy_types_movement_type_check
    CHECK (movement_type IN ('normal', 'brutal')),
  CONSTRAINT enemy_types_body_type_check
    CHECK (body_type IN ('balanced', 'light', 'heavy'))
);

-- ─────────────────────────────────────────────────────────────────────────
-- sprites — imagens de inimigo (referência e spritesheet)
-- ─────────────────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS public.sprites (
  id              uuid        NOT NULL DEFAULT gen_random_uuid(),
  enemy_type_id   uuid        NOT NULL,
  type            text        NOT NULL,
  image_url       text        NOT NULL,
  prompt          text,
  negative_prompt text,
  llm_provider    text,
  seed            bigint,
  created_at      timestamptz DEFAULT now(),
  CONSTRAINT sprites_pkey PRIMARY KEY (id),
  CONSTRAINT sprites_enemy_type_id_fkey
    FOREIGN KEY (enemy_type_id) REFERENCES public.enemy_types(id) ON DELETE CASCADE,
  CONSTRAINT sprites_type_check CHECK (type IN ('reference', 'spritesheet'))
);

-- ─────────────────────────────────────────────────────────────────────────
-- background_layers — camadas de parallax do cenário
-- ─────────────────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS public.background_layers (
  id              uuid        NOT NULL DEFAULT gen_random_uuid(),
  phase_id        uuid        NOT NULL,
  layer           text        NOT NULL,
  image_url       text        NOT NULL,
  prompt          text,
  negative_prompt text,
  llm_provider    text,
  created_at      timestamptz DEFAULT now(),
  seed            bigint,
  CONSTRAINT background_layers_pkey PRIMARY KEY (id),
  CONSTRAINT background_layers_phase_id_fkey
    FOREIGN KEY (phase_id) REFERENCES public.phases(id) ON DELETE CASCADE,
  CONSTRAINT background_layers_layer_check
    CHECK (layer IN ('far', 'mid', 'intermediary', 'near'))
);

-- ─────────────────────────────────────────────────────────────────────────
-- phase_enemies — associação (fase ↔ tipo de inimigo)
-- ─────────────────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS public.phase_enemies (
  id            uuid NOT NULL DEFAULT gen_random_uuid(),
  phase_id      uuid NOT NULL,
  enemy_type_id uuid NOT NULL,
  CONSTRAINT phase_enemies_pkey PRIMARY KEY (id),
  CONSTRAINT phase_enemies_phase_id_fkey
    FOREIGN KEY (phase_id) REFERENCES public.phases(id) ON DELETE CASCADE,
  CONSTRAINT phase_enemies_enemy_type_id_fkey
    FOREIGN KEY (enemy_type_id) REFERENCES public.enemy_types(id) ON DELETE CASCADE
);

-- ─────────────────────────────────────────────────────────────────────────
-- Índices
--   FKs usadas nos joins da Edge Function /phase e ordenação de /phases.
-- ─────────────────────────────────────────────────────────────────────────
CREATE INDEX IF NOT EXISTS idx_enemy_types_phase_id
  ON public.enemy_types (phase_id);

CREATE INDEX IF NOT EXISTS idx_sprites_enemy_type_id
  ON public.sprites (enemy_type_id);

CREATE INDEX IF NOT EXISTS idx_background_layers_phase_id
  ON public.background_layers (phase_id);

CREATE INDEX IF NOT EXISTS idx_phase_enemies_phase_id
  ON public.phase_enemies (phase_id);

CREATE INDEX IF NOT EXISTS idx_phase_enemies_enemy_type_id
  ON public.phase_enemies (enemy_type_id);

CREATE INDEX IF NOT EXISTS idx_phases_created_at_desc
  ON public.phases (created_at DESC);
