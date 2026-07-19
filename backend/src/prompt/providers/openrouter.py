import os
import requests
from .base import BaseProvider

# Free-tier models only (`:free` suffix — no charges).
# Ordered by capability; fallback tried in sequence if one fails.
_FREE_MODELS = [
    "deepseek/deepseek-v4-flash:free",
    "google/gemma-4-31b-it:free",
    "google/gemma-4-26b-a4b-it:free",
]

_SITE_URL = "https://github.com/kvchaves/PhaseGen"
_SITE_NAME = "PhaseGen"


class OpenRouterProvider(BaseProvider):

    API_URL = "https://openrouter.ai/api/v1/chat/completions"

    def __init__(self):
        self.api_key = os.getenv("OPENROUTER_API_KEY")
        if not self.api_key:
            raise EnvironmentError("OPENROUTER_API_KEY não definida no .env")

    def complete(self, system: str, user: str) -> str:
        last_exc: Exception | None = None

        for model in _FREE_MODELS:
            try:
                response = requests.post(
                    self.API_URL,
                    headers={
                        "Authorization": f"Bearer {self.api_key}",
                        "Content-Type": "application/json",
                        "HTTP-Referer": _SITE_URL,
                        "X-Title": _SITE_NAME,
                    },
                    json={
                        "model": model,
                        "messages": [
                            {"role": "system", "content": system},
                            {"role": "user",   "content": user},
                        ],
                        "temperature": 0.7,
                        "max_tokens": 1024,
                    },
                    timeout=30,
                )
                response.raise_for_status()
                return response.json()["choices"][0]["message"]["content"]
            except requests.exceptions.HTTPError as e:
                # 429 should propagate so the caller can apply the cooldown.
                if e.response is not None and e.response.status_code == 429:
                    raise
                last_exc = e
                continue
            except Exception as e:
                last_exc = e
                continue

        raise RuntimeError(f"Todos os modelos OpenRouter falharam: {last_exc}")
