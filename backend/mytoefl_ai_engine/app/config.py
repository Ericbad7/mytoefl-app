"""MYTOEFL AI ENGINE — Configuration & Security Settings."""

from __future__ import annotations

import os
from dataclasses import dataclass


@dataclass(frozen=True)
class EngineSettings:
    app_name: str = "MYTOEFL AI ENGINE"
    app_version: str = "1.0.0"
    database_url: str = os.getenv(
        "MYTOEFL_DATABASE_URL",
        "sqlite:///./mytoefl_ai_engine.db",
    )
    api_token: str = os.getenv("MYTOEFL_API_TOKEN", "")
    primary_provider: str = os.getenv("MYTOEFL_LLM_PROVIDER", "gemini")
    gemini_api_key: str = os.getenv("GEMINI_API_KEY", "")
    gemini_model: str = os.getenv("GEMINI_MODEL", "gemini-3.5-flash-lite")
    openai_api_key: str = os.getenv("OPENAI_API_KEY", "")
    openai_model: str = os.getenv("OPENAI_MODEL", "gpt-4o-mini")
    ollama_base_url: str = os.getenv("OLLAMA_BASE_URL", "")
    ollama_model: str = os.getenv("OLLAMA_MODEL", "llama3.1")
    rate_limit_per_minute: int = int(os.getenv("MYTOEFL_RATE_LIMIT_RPM", "60"))
    require_content_validation: bool = (
        os.getenv("MYTOEFL_REQUIRE_VALIDATION", "true").lower() == "true"
    )


def get_settings() -> EngineSettings:
    return EngineSettings()
