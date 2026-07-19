"""
Dev tool — testa a geração de prompt via LLM. Executar a partir de backend/:
    python tests/test_prompt.py [bioma]

NÃO é um teste do pytest: a execução fica sob `if __name__ == "__main__"`,
então a coleta do pytest apenas importa o módulo (sem chamadas de rede).
"""
import sys
from pathlib import Path

from dotenv import load_dotenv

# tests/ -> backend/ ; garante que src/ esteja no path e carrega backend/.env
_BACKEND_DIR = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(_BACKEND_DIR / "src"))
load_dotenv(_BACKEND_DIR / ".env")

from prompt.builder import gerar_conceito, VALID_BIOMES


def main() -> None:
    biome = sys.argv[1] if len(sys.argv) > 1 else "cave"
    if biome not in VALID_BIOMES:
        print(f"Biome '{biome}' unknown. Valid: {sorted(VALID_BIOMES)}")
        sys.exit(1)

    print(f"[Teste] Gerando conceito para bioma: {biome}\n")

    result = gerar_conceito(biome)

    print(f"Provider      : {result['provider']}")
    print(f"Enemy         : {result['enemy']}")
    print()
    for layer, text in result["prompts"].items():
        print(f"[{layer}]")
        print(f"  {text[:120]}{'...' if len(text) > 120 else ''}")


if __name__ == "__main__":
    main()
