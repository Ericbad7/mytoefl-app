"""
MYTOEFL AI ENGINE — Provider-Agnostic LLM Abstraction Layer.
Supports Gemini (primary), OpenAI, self-hosted Ollama, and a deterministic
offline pedagogical fallback so the engine never crashes without network/keys.
"""

from __future__ import annotations

import json
import os
from abc import ABC, abstractmethod
from dataclasses import dataclass
from typing import Any

import httpx


@dataclass
class LLMResponse:
    text: str
    provider: str
    model: str
    is_online: bool


class LLMProvider(ABC):
    name: str = "base"

    @abstractmethod
    def is_available(self) -> bool:
        ...

    @abstractmethod
    def generate(
        self,
        *,
        system_prompt: str,
        user_prompt: str,
        temperature: float = 0.3,
        max_tokens: int = 1600,
    ) -> LLMResponse | None:
        ...


class GeminiProvider(LLMProvider):
    name = "gemini"

    def __init__(self, api_key: str, model: str = "gemini-2.5-flash") -> None:
        self.api_key = api_key.strip()
        self.model = model

    def is_available(self) -> bool:
        return bool(self.api_key)

    def generate(
        self,
        *,
        system_prompt: str,
        user_prompt: str,
        temperature: float = 0.3,
        max_tokens: int = 1600,
    ) -> LLMResponse | None:
        if not self.is_available():
            return None
        url = f"https://generativelanguage.googleapis.com/v1beta/models/{self.model}:generateContent"
        payload = {
            "systemInstruction": {"parts": [{"text": system_prompt}]},
            "contents": [{"role": "user", "parts": [{"text": user_prompt}]}],
            "generationConfig": {
                "temperature": temperature,
                "maxOutputTokens": max_tokens,
            },
        }
        try:
            with httpx.Client(timeout=20.0) as client:
                r = client.post(
                    url,
                    headers={"x-goog-api-key": self.api_key, "Content-Type": "application/json"},
                    json=payload,
                )
                if r.status_code != 200:
                    return None
                data = r.json()
                parts = (
                    data.get("candidates", [{}])[0]
                    .get("content", {})
                    .get("parts", [])
                )
                text = "\n".join(p.get("text", "") for p in parts if p.get("text")).strip()
                if text:
                    return LLMResponse(text=text, provider=self.name, model=self.model, is_online=True)
        except Exception:
            return None
        return None


class OpenAIProvider(LLMProvider):
    name = "openai"

    def __init__(self, api_key: str, model: str = "gpt-4o-mini") -> None:
        self.api_key = api_key.strip()
        self.model = model

    def is_available(self) -> bool:
        return bool(self.api_key)

    def generate(
        self,
        *,
        system_prompt: str,
        user_prompt: str,
        temperature: float = 0.3,
        max_tokens: int = 1600,
    ) -> LLMResponse | None:
        if not self.is_available():
            return None
        try:
            with httpx.Client(timeout=20.0) as client:
                r = client.post(
                    "https://api.openai.com/v1/chat/completions",
                    headers={
                        "Authorization": f"Bearer {self.api_key}",
                        "Content-Type": "application/json",
                    },
                    json={
                        "model": self.model,
                        "temperature": temperature,
                        "max_tokens": max_tokens,
                        "messages": [
                            {"role": "system", "content": system_prompt},
                            {"role": "user", "content": user_prompt},
                        ],
                    },
                )
                if r.status_code != 200:
                    return None
                text = (
                    r.json()
                    .get("choices", [{}])[0]
                    .get("message", {})
                    .get("content", "")
                    .strip()
                )
                if text:
                    return LLMResponse(text=text, provider=self.name, model=self.model, is_online=True)
        except Exception:
            return None
        return None


class OllamaProvider(LLMProvider):
    name = "ollama"

    def __init__(self, base_url: str, model: str = "llama3.1") -> None:
        self.base_url = base_url.rstrip("/")
        self.model = model

    def is_available(self) -> bool:
        return bool(self.base_url)

    def generate(
        self,
        *,
        system_prompt: str,
        user_prompt: str,
        temperature: float = 0.3,
        max_tokens: int = 1600,
    ) -> LLMResponse | None:
        if not self.is_available():
            return None
        try:
            with httpx.Client(timeout=25.0) as client:
                r = client.post(
                    f"{self.base_url}/api/chat",
                    json={
                        "model": self.model,
                        "stream": False,
                        "options": {"temperature": temperature, "num_predict": max_tokens},
                        "messages": [
                            {"role": "system", "content": system_prompt},
                            {"role": "user", "content": user_prompt},
                        ],
                    },
                )
                if r.status_code != 200:
                    return None
                text = r.json().get("message", {}).get("content", "").strip()
                if text:
                    return LLMResponse(text=text, provider=self.name, model=self.model, is_online=True)
        except Exception:
            return None
        return None


class ProviderRegistry:
    """Routes LLM calls across configured providers with independent-verifier support."""

    def __init__(self, providers: list[LLMProvider]) -> None:
        self.providers = providers

    @classmethod
    def from_env(cls) -> "ProviderRegistry":
        primary = os.getenv("MYTOEFL_LLM_PROVIDER", "gemini").lower()
        gemini = GeminiProvider(
            api_key=os.getenv("GEMINI_API_KEY", ""),
            model=os.getenv("GEMINI_MODEL", "gemini-2.5-flash"),
        )
        openai = OpenAIProvider(
            api_key=os.getenv("OPENAI_API_KEY", ""),
            model=os.getenv("OPENAI_MODEL", "gpt-4o-mini"),
        )
        ollama = OllamaProvider(
            base_url=os.getenv("OLLAMA_BASE_URL", ""),
            model=os.getenv("OLLAMA_MODEL", "llama3.1"),
        )
        ordered = [gemini, openai, ollama]
        if primary == "openai":
            ordered = [openai, gemini, ollama]
        elif primary == "ollama":
            ordered = [ollama, gemini, openai]
        return cls(ordered)

    def active_provider_names(self) -> list[str]:
        return [p.name for p in self.providers if p.is_available()]

    def generate(
        self,
        *,
        system_prompt: str,
        user_prompt: str,
        temperature: float = 0.3,
        max_tokens: int = 1600,
        exclude_provider: str | None = None,
    ) -> LLMResponse | None:
        for provider in self.providers:
            if exclude_provider and provider.name == exclude_provider:
                continue
            if not provider.is_available():
                continue
            res = provider.generate(
                system_prompt=system_prompt,
                user_prompt=user_prompt,
                temperature=temperature,
                max_tokens=max_tokens,
            )
            if res is not None:
                return res
        return None


def extract_json_object(raw: str) -> dict[str, Any] | None:
    cleaned = raw.strip()
    if cleaned.startswith("```"):
        cleaned = cleaned.split("\n", 1)[-1]
        if cleaned.endswith("```"):
            cleaned = cleaned[:-3]
    start = cleaned.find("{")
    end = cleaned.rfind("}")
    if start == -1 or end <= start:
        return None
    try:
        parsed = json.loads(cleaned[start : end + 1])
        return parsed if isinstance(parsed, dict) else None
    except Exception:
        return None
