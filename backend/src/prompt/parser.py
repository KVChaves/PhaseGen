import json
import re


REQUIRED_KEYS = {"prompt", "negative_prompt"}
BLOCKED_TERMS = {"<", ">", "javascript", "http", "curl"}


def parse(raw: str) -> dict:
    """
    Recebe o texto bruto do LLM e retorna {"prompt": ..., "negative_prompt": ...}.
    Lança ValueError se a resposta for inválida.
    """
    # Remove blocos markdown que o LLM insiste em colocar
    cleaned = re.sub(r"```json|```", "", raw).strip()

    # Tenta parse direto
    data = _try_parse(cleaned)

    # Se falhou, tenta extrair o primeiro JSON do texto
    if data is None:
        match = re.search(r"\{.*\}", cleaned, re.DOTALL)
        if match:
            data = _try_parse(match.group())

    if data is None:
        raise ValueError(f"Não foi possível extrair JSON da resposta: {raw[:200]}")

    # Valida campos obrigatórios
    missing = REQUIRED_KEYS - data.keys()
    if missing:
        raise ValueError(f"Campos ausentes na resposta do LLM: {missing}")

    # Valida tamanho mínimo
    if len(data["prompt"]) < 20:
        raise ValueError(f"Prompt muito curto: {data['prompt']}")

    # Valida termos bloqueados
    for term in BLOCKED_TERMS:
        if term in data["prompt"]:
            raise ValueError(f"Termo bloqueado no prompt: {term}")

    return data


def _try_parse(text: str) -> dict | None:
    try:
        result = json.loads(text)
        if isinstance(result, dict):
            return result
    except json.JSONDecodeError:
        pass
    return None