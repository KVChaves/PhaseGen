# PhaseGen

[![backend-tests](https://github.com/KVChaves/PhaseGen_tcc/actions/workflows/tests.yml/badge.svg)](https://github.com/KVChaves/PhaseGen_tcc/actions/workflows/tests.yml)

Pipeline autônomo de geração procedural de assets visuais para jogos 2D utilizando IA generativa.

O PhaseGen integra LLMs para construção inteligente de prompts descritivos e Stable Diffusion 1.5 (via ComfyUI) para síntese de spritesheets de personagens e backgrounds em parallax. Os assets gerados são armazenados em cloud junto a metadados estruturados, permitindo que uma fase completa seja montada e jogada em tempo real pela engine Godot — sem nenhum asset pré-definido pelo desenvolvedor.

---

## Como funciona

Cada ciclo de geração executa as seguintes etapas de forma autônoma:

1. **Seleção de bioma** — consulta os 5 biomas gerados mais recentemente no Supabase e escolhe aleatoriamente entre os demais para evitar repetição.
2. **Geração de conceito via LLM** — um dos provedores (Groq, OpenRouter ou Gemini) recebe o bioma e retorna um JSON com o nome do inimigo e cinco prompts para o Stable Diffusion (NPC, far layer, middle layer, intermediary layer e near layer). Se a resposta reprovar na validação, os demais provedores são tentados em sequência.
3. **Geração de personagem e objetivo** *(em paralelo)*:
   - **ComfyUI** gera o reference frame do personagem e, após reinício para liberar VRAM, gera o spritesheet.
   - **LLM** gera o objetivo da fase (`ELIMINATE_ALL`, `SURVIVE_TIME`, etc.) e a fala de introdução do inimigo em português.
4. **Geração de background** — as quatro camadas de parallax (far → middle → intermediary → near) são geradas sequencialmente pelo ComfyUI.
5. **Pós-processamento** — chroma key remove o fundo do spritesheet e das camadas middle e intermediary.
6. **Upload** — todos os assets e metadados são enviados ao Supabase e ficam disponíveis para o cliente Godot.

### Biomas suportados

`snow` · `desert` · `forest` · `jungle` · `swamp` · `cave` · `crystal` · `volcanic` · `graveyard` · `ruins` · `mechanical` · `corrupted`

### Tipos de objetivo

| Tipo | Descrição |
|---|---|
| `ELIMINATE_ALL` | Derrotar todos os inimigos |
| `ELIMINATE_COUNT` | Derrotar N inimigos |
| `ELIMINATE_FAST` | Derrotar todos dentro do tempo limite |
| `ELIMINATE_WITHOUT_DAMAGE` | Vencer sem receber dano |
| `ELIMINATE_BODYTYPE` | Derrotar inimigos de um tipo de corpo específico |
| `LAST_STANDING` | Ser o último sobrevivente |
| `SURVIVE_TIME` | Sobreviver por X segundos |
| `SURVIVE_LOW_HP` | Sobreviver com pouca vida por X segundos |
| `SURVIVE_WAVES` | Sobreviver a N ondas de inimigos |

---

## Estrutura do repositório

```
PhaseGen/
├── backend/                  # Pipeline de geração e servidor de controle
│   ├── src/
│   │   ├── dashboard_server.py     # Servidor FastAPI + WebSocket + loop de geração
│   │   ├── comfyui_client.py       # Cliente ComfyUI (submissão de workflows, restart de VRAM)
│   │   ├── chroma_key.py           # Remoção de fundo por chroma key
│   │   ├── cycle_metrics.py        # Coleta de métricas por ciclo
│   │   ├── metrics_writer.py       # Persistência de métricas em JSON
│   │   ├── prompt/
│   │   │   ├── builder.py          # Geração de conceito visual via LLM
│   │   │   ├── objective_builder.py # Geração de objetivo e fala do inimigo
│   │   │   ├── prompts.json        # System/user prompts para geração de conceito
│   │   │   ├── objective_prompt.json
│   │   │   └── providers/          # Groq, Gemini, OpenRouter
│   │   ├── storage/
│   │   │   ├── supabase_client.py  # Cliente Supabase (service key)
│   │   │   ├── metadata_writer.py  # Upload de fase completa para o Supabase
│   │   │   └── uploader.py
│   │   └── config/
│   │       └── chroma_config.json  # Thresholds e pontos de amostra do chroma key
│   ├── workflows/
│   │   ├── api/                    # Workflows ComfyUI em formato API JSON
│   │   └── inputs/                 # Imagens de referência por camada e body type
│   ├── requirements.txt
│   └── requirements-dev.txt
│
└── phasegen-godot/           # Cliente Godot 4
    ├── autoloads/
    │   ├── supabase.gd             # Requisições HTTP às Edge Functions
    │   ├── cache_manager.gd        # Cache em memória (TTL 5 min) sobre o Supabase
    │   ├── biome_config.gd         # Configurações visuais dos 12 biomas
    │   ├── audio.gd
    │   ├── asset_loader.gd
    │   └── ...
    └── scenes/
        ├── phase.gd                # Cena principal — delega para sub-scripts
        ├── phase_loading.gd        # Carregamento e intro da fase
        ├── phase_parallax.gd       # Parallax e efeitos atmosféricos
        ├── phase_camera.gd
        ├── phase_bounds.gd         # Chão, player, inimigos, partículas
        ├── phase_hud.gd
        ├── player.gd
        ├── enemy.gd
        ├── objective_manager.gd
        └── ...
```

---

## Pré-requisitos

| Componente | Versão |
|---|---|
| Python | 3.10+ |
| Godot | 4.x |
| ComfyUI | Instalação local com SD 1.5 |

**Chaves de API necessárias** (ao menos uma):
- `GROQ_API_KEY`
- `GEMINI_API_KEY`
- `OPENROUTER_API_KEY`

**Supabase:**
- `SUPABASE_URL`
- `SUPABASE_SERVICE_KEY`

---

## Configuração do backend

```bash
cd backend
python -m venv venv
venv\Scripts\activate        # Windows
pip install -r requirements.txt -r requirements-dev.txt
```

Crie o arquivo `backend/.env` a partir do exemplo:

```bash
cp backend/.env.example backend/.env
# Preencha as variáveis de ambiente no .env
```

Inicie o servidor de controle:

```bash
python backend/src/dashboard_server.py
# Dashboard disponível em http://localhost:5000
```

O dashboard expõe:
- Controle do loop de geração (iniciar, parar, parada agendada)
- Status do ComfyUI e dos provedores LLM
- Log em tempo real via WebSocket
- Métricas por ciclo e histórico de sessões
- Configuração de thresholds do chroma key por camada

---

## Configuração do cliente Godot

Abra o projeto em `phasegen-godot/` no Godot 4. A chave anônima do Supabase já está embutida no autoload `supabase.gd` — ela é pública por design (RLS restringe a leitura apenas).

Para selecionar uma fase específica ao iniciar, defina o ProjectSetting:

```
phasegen/selected_phase_id = "<uuid-da-fase>"
```

Deixando vazio, a primeira fase disponível no Supabase é carregada automaticamente.

---

## Testes

A suíte de testes do backend é isolada — não requer GPU, ComfyUI, Supabase ou acesso à rede — e roda automaticamente via GitHub Actions a cada push em `backend/`.

```bash
cd backend
python -m pytest -ra
```
