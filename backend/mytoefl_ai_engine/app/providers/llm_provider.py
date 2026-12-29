"""
MYTOEFL AI ENGINE — Provider-Agnostic LLM Abstraction Layer.
Supports Gemini (primary), OpenAI, self-hosted Ollama, and a deterministic
offline pedagogical fallback so the engine never crashes without network/keys.
"""

from __future__ import annotations

import json
import os
import time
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
        history: list[dict[str, str]] | None = None,
    ) -> LLMResponse | None:
        ...


class GeminiProvider(LLMProvider):
    name = "gemini"

    def __init__(self, api_key: str, model: str = "gemini-3.5-flash-lite") -> None:
        self.api_key = api_key.strip()
        self.model = model
        self._resolved_model: str | None = None

    def is_available(self) -> bool:
        return bool(self.api_key)

    def _discover_fallback_model(self, client: httpx.Client) -> str | None:
        """Auto-discovers an active flash model via /v1beta/models if the configured model returns 404."""
        try:
            r = client.get(
                "https://generativelanguage.googleapis.com/v1beta/models",
                headers={"x-goog-api-key": self.api_key},
                timeout=15.0,
            )
            if r.status_code != 200:
                return None
            usable = [
                str(m.get("name", "")).removeprefix("models/")
                for m in r.json().get("models", [])
                if "generateContent" in m.get("supportedGenerationMethods", [])
                and str(m.get("name", "")).startswith("models/gemini")
            ]
            for preferred in (
                "gemini-3.5-flash-lite",
                "gemini-3.5-flash",
                "gemini-3.0-flash",
                "gemini-2.5-flash-lite",
            ):
                if preferred in usable:
                    return preferred
            flash = [m for m in usable if "flash" in m and "tts" not in m and "image" not in m]
            if flash:
                return sorted(flash)[-1]
            return usable[0] if usable else None
        except Exception:
            return None

    _FLUTTER_RUBRIC_SCHEMA: dict[str, Any] = {
        "type": "OBJECT",
        "properties": {
            "overall_band": {"type": "NUMBER"},
            "heard_transcript": {"type": "STRING"},
            "summary_fr": {"type": "STRING"},
            "criteria": {
                "type": "ARRAY",
                "items": {
                    "type": "OBJECT",
                    "properties": {
                        "label_fr": {"type": "STRING"},
                        "band": {"type": "NUMBER"},
                        "note_fr": {"type": "STRING"},
                    },
                    "required": ["label_fr", "band", "note_fr"],
                },
            },
            "corrections": {"type": "ARRAY", "items": {"type": "STRING"}},
            "next_step_fr": {"type": "STRING"},
        },
        "required": ["overall_band", "summary_fr", "criteria", "corrections", "next_step_fr"],
    }

    def _post_gemini(self, payload: dict[str, Any], *, timeout: float) -> LLMResponse | None:
        active_model = self._resolved_model or self.model
        try:
            with httpx.Client(timeout=timeout) as client:
                discovered_once = False
                for attempt in range(3):
                    url = f"https://generativelanguage.googleapis.com/v1beta/models/{active_model}:generateContent"
                    r = client.post(
                        url,
                        headers={"x-goog-api-key": self.api_key, "Content-Type": "application/json"},
                        json=payload,
                    )
                    if r.status_code == 404 and not discovered_once:
                        discovered_once = True
                        fallback = self._discover_fallback_model(client)
                        if fallback and fallback != active_model:
                            active_model = fallback
                            self._resolved_model = fallback
                            continue
                        return None
                    if r.status_code in (429, 502, 503, 504) and attempt < 2:
                        time.sleep(2.0 * (attempt + 1))
                        continue
                    if r.status_code != 200:
                        return None
                    data = r.json()
                    parts = (
                        data.get("candidates", [{}])[0]
                        .get("content", {})
                        .get("parts", [])
                    )
                    text = "\n".join(
                        p.get("text", "")
                        for p in parts
                        if p.get("text") and not p.get("thought")
                    ).strip()
                    if text:
                        self._resolved_model = active_model
                        return LLMResponse(text=text, provider=self.name, model=active_model, is_online=True)
                    return None
        except Exception:
            return None
        return None

    def generate(
        self,
        *,
        system_prompt: str,
        user_prompt: str,
        temperature: float = 0.3,
        max_tokens: int = 1600,
        history: list[dict[str, str]] | None = None,
    ) -> LLMResponse | None:
        if not self.is_available():
            return None
        gen_cfg: dict[str, Any] = {
            "temperature": temperature,
            "maxOutputTokens": max(max_tokens, 2400) if max_tokens >= 1000 else max_tokens,
        }
        if "json valide" in user_prompt.lower() or "json" in system_prompt.lower():
            gen_cfg["responseMimeType"] = "application/json"
            if '"overall_band"' in user_prompt and '"label_fr"' in user_prompt:
                gen_cfg["responseSchema"] = self._FLUTTER_RUBRIC_SCHEMA
        contents: list[dict[str, Any]] = []
        for turn in (history or [])[-20:]:
            txt = str(turn.get("content", "")).strip()
            if not txt:
                continue
            g_role = "model" if turn.get("role") == "assistant" else "user"
            if not contents and g_role != "user":
                continue
            if contents and contents[-1]["role"] == g_role:
                contents[-1]["parts"].append({"text": txt})
            else:
                contents.append({"role": g_role, "parts": [{"text": txt}]})
        if contents and contents[-1]["role"] == "user":
            contents[-1]["parts"].append({"text": user_prompt})
        else:
            contents.append({"role": "user", "parts": [{"text": user_prompt}]})
        payload = {
            "systemInstruction": {"parts": [{"text": system_prompt}]},
            "contents": contents,
            "generationConfig": gen_cfg,
        }
        return self._post_gemini(payload, timeout=25.0)

    def generate_multimodal(
        self,
        *,
        system_prompt: str,
        user_prompt: str,
        audio_clips_b64: list[str],
        mime_type: str = "audio/mp4",
        temperature: float = 0.25,
        max_tokens: int = 2400,
    ) -> LLMResponse | None:
        if not self.is_available():
            return None
        parts: list[dict[str, Any]] = [{"text": user_prompt}]
        for b64 in audio_clips_b64:
            if b64:
                parts.append({"inlineData": {"mimeType": mime_type, "data": b64}})
        gen_cfg: dict[str, Any] = {
            "temperature": temperature,
            "maxOutputTokens": max(max_tokens, 2400) if max_tokens >= 1000 else max_tokens,
        }
        if "json valide" in user_prompt.lower() or "json" in system_prompt.lower():
            gen_cfg["responseMimeType"] = "application/json"
            if '"overall_band"' in user_prompt and '"label_fr"' in user_prompt:
                gen_cfg["responseSchema"] = self._FLUTTER_RUBRIC_SCHEMA
        payload = {
            "systemInstruction": {"parts": [{"text": system_prompt}]},
            "contents": [{"role": "user", "parts": parts}],
            "generationConfig": gen_cfg,
        }
        return self._post_gemini(payload, timeout=45.0)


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
        history: list[dict[str, str]] | None = None,
    ) -> LLMResponse | None:
        if not self.is_available():
            return None
        messages: list[dict[str, str]] = [{"role": "system", "content": system_prompt}]
        for turn in (history or [])[-20:]:
            txt = str(turn.get("content", "")).strip()
            if txt:
                messages.append(
                    {
                        "role": "assistant" if turn.get("role") == "assistant" else "user",
                        "content": txt,
                    }
                )
        messages.append({"role": "user", "content": user_prompt})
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
                        "messages": messages,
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
        history: list[dict[str, str]] | None = None,
    ) -> LLMResponse | None:
        if not self.is_available():
            return None
        messages: list[dict[str, str]] = [{"role": "system", "content": system_prompt}]
        for turn in (history or [])[-20:]:
            txt = str(turn.get("content", "")).strip()
            if txt:
                messages.append(
                    {
                        "role": "assistant" if turn.get("role") == "assistant" else "user",
                        "content": txt,
                    }
                )
        messages.append({"role": "user", "content": user_prompt})
        try:
            with httpx.Client(timeout=25.0) as client:
                r = client.post(
                    f"{self.base_url}/api/chat",
                    json={
                        "model": self.model,
                        "stream": False,
                        "options": {"temperature": temperature, "num_predict": max_tokens},
                        "messages": messages,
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
            model=os.getenv("GEMINI_MODEL", "gemini-3.5-flash-lite"),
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
        history: list[dict[str, str]] | None = None,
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
                history=history,
            )
            if res is not None:
                return res
        return None

    def generate_multimodal(
        self,
        *,
        system_prompt: str,
        user_prompt: str,
        audio_clips_b64: list[str],
        mime_type: str = "audio/mp4",
        temperature: float = 0.25,
        max_tokens: int = 1600,
    ) -> LLMResponse | None:
        for provider in self.providers:
            if not provider.is_available():
                continue
            fn = getattr(provider, "generate_multimodal", None)
            if callable(fn):
                res = fn(
                    system_prompt=system_prompt,
                    user_prompt=user_prompt,
                    audio_clips_b64=audio_clips_b64,
                    mime_type=mime_type,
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
        parsed = json.loads(cleaned[start : end + 1], strict=False)
        return parsed if isinstance(parsed, dict) else None
    except Exception:
        return None
