import os
import requests
from .base import BaseProvider


class GeminiProvider(BaseProvider):

    MODEL = "gemini-2.0-flash"

    def __init__(self):
        self.api_key = os.getenv("GEMINI_API_KEY")
        if not self.api_key:
            raise EnvironmentError("GEMINI_API_KEY não definida no .env")

    def complete(self, system: str, user: str) -> str:
        url = (
            f"https://generativelanguage.googleapis.com/v1beta/models/"
            f"{self.MODEL}:generateContent"
        )
        response = requests.post(
            url,
            headers={
                "x-goog-api-key": self.api_key,
                "Content-Type": "application/json",
            },
            json={
                "system_instruction": {"parts": [{"text": system}]},
                "contents": [{"role": "user", "parts": [{"text": user}]}],
                "generationConfig": {"temperature": 0.7, "maxOutputTokens": 2048},
            },
            timeout=30,
        )
        response.raise_for_status()
        data       = response.json()
        candidates = data.get("candidates", [])
        if not candidates:
            block = data.get("promptFeedback", {}).get("blockReason", "unknown")
            raise RuntimeError(f"Gemini: nenhum candidato na resposta (blockReason={block})")
        return candidates[0]["content"]["parts"][0]["text"]