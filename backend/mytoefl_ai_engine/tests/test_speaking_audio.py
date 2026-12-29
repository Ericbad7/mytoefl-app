"""Verification tests for POST /v1/evaluate/speaking-audio (Render multimodal Speaking)."""

from __future__ import annotations

import base64
import sys
from pathlib import Path

from fastapi.testclient import TestClient

BACKEND_ROOT = Path(__file__).resolve().parents[1]
if str(BACKEND_ROOT) not in sys.path:
    sys.path.insert(0, str(BACKEND_ROOT))

from app.config import EngineSettings
from app.main import create_app
from app.providers.llm_provider import LLMProvider, LLMResponse, ProviderRegistry


class _FakeMultimodalProvider(LLMProvider):
    name = "gemini"

    def is_available(self) -> bool:
        return True

    def generate(self, *, system_prompt: str, user_prompt: str, temperature: float = 0.3, max_tokens: int = 1600) -> LLMResponse | None:
        return LLMResponse(text='{"overall_band": 4.0}', provider="gemini", model="fake", is_online=True)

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
        assert len(audio_clips_b64) >= 1
        assert mime_type == "audio/mp4"
        return LLMResponse(
            text=(
                '{"overall_band": 4.5, "heard_transcript": "Sample spoken answer.", '
                '"summary_fr": "Bonne articulation.", "criteria": ['
                '{"label_fr": "Prononciation & Prosodie", "band": 4.5, "note_fr": "Clair"}], '
                '"corrections": [], "next_step_fr": "Continuer."}'
            ),
            provider="gemini",
            model="gemini-2.5-flash",
            is_online=True,
        )


def _make_client(
    tmp_path: Path,
    *,
    api_token: str = "secret_tok",
    providers: list[LLMProvider] | None = None,
) -> TestClient:
    cfg = EngineSettings(
        database_url=f"sqlite:///{(tmp_path / 'speaking.db').as_posix()}",
        api_token=api_token,
    )
    reg = ProviderRegistry(providers if providers is not None else [_FakeMultimodalProvider()])
    return TestClient(create_app(settings=cfg, llm_registry=reg))


def test_speaking_audio_requires_bearer_token(tmp_path: Path) -> None:
    client = _make_client(tmp_path, api_token="tok_123")
    clip = base64.b64encode(b"fake_m4a_payload").decode("ascii")
    res = client.post(
        "/v1/evaluate/speaking-audio",
        json={"prompt": "Evaluate this speaking interview.", "audio_clips_b64": [clip]},
    )
    assert res.status_code == 401


def test_speaking_audio_routes_multimodal_clips_successfully(tmp_path: Path) -> None:
    client = _make_client(tmp_path, api_token="tok_123")
    clip = base64.b64encode(b"fake_m4a_payload_data").decode("ascii")
    res = client.post(
        "/v1/evaluate/speaking-audio",
        headers={"Authorization": "Bearer tok_123"},
        json={
            "prompt": "Evaluate this TOEFL Speaking interview.",
            "audio_clips_b64": [clip, clip],
            "mime_type": "audio/mp4",
        },
    )
    assert res.status_code == 200
    body = res.json()
    assert body["is_online"] is True
    assert body["acoustic_evaluated"] is True
    assert body["provider"] == "gemini"
    assert '"overall_band": 4.5' in body["text"]


def test_speaking_audio_rejects_too_many_clips_413(tmp_path: Path) -> None:
    client = _make_client(tmp_path, api_token="")
    clip = base64.b64encode(b"clip").decode("ascii")
    res = client.post(
        "/v1/evaluate/speaking-audio",
        json={"prompt": "Evaluate 5 clips.", "audio_clips_b64": [clip] * 5},
    )
    assert res.status_code == 413


def test_speaking_audio_rejects_oversized_clip_413(tmp_path: Path) -> None:
    client = _make_client(tmp_path, api_token="")
    big_clip = base64.b64encode(b"x" * (2 * 1024 * 1024 + 16)).decode("ascii")
    res = client.post(
        "/v1/evaluate/speaking-audio",
        json={"prompt": "Evaluate big clip.", "audio_clips_b64": [big_clip]},
    )
    assert res.status_code == 413


def test_speaking_audio_returns_acoustic_false_when_offline(tmp_path: Path) -> None:
    client = _make_client(tmp_path, api_token="", providers=[])
    clip = base64.b64encode(b"valid_small_clip").decode("ascii")
    res = client.post(
        "/v1/evaluate/speaking-audio",
        json={"prompt": "Evaluate offline speaking.", "audio_clips_b64": [clip]},
    )
    assert res.status_code == 200
    body = res.json()
    assert body["is_online"] is False
    assert body["acoustic_evaluated"] is False
    assert body["text"] == ""
