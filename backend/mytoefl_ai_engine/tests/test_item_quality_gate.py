"""Tests for the unified backend psychometric & ETS 2026 Item Quality Gate."""

from __future__ import annotations

import sys
from pathlib import Path

from fastapi.testclient import TestClient

BACKEND_ROOT = Path(__file__).resolve().parents[1]
if str(BACKEND_ROOT) not in sys.path:
    sys.path.insert(0, str(BACKEND_ROOT))

from app.config import EngineSettings
from app.main import create_app
from app.providers.llm_provider import ProviderRegistry
from app.services.item_quality_gate import check_ctest_blank, check_mcq


def _make_client(tmp_path: Path) -> TestClient:
    cfg = EngineSettings(
        database_url=f"sqlite:///{(tmp_path / 'gate.db').as_posix()}",
        api_token="",
        require_content_validation=True,
    )
    return TestClient(create_app(settings=cfg, llm_registry=ProviderRegistry([])))


def test_quality_gate_rejects_psychometric_defects() -> None:
    # 1. Severe length bias
    v_len = check_mcq(
        question="What is the primary goal of the university policy?",
        choices=[
            "Save paper",
            "Cut costs",
            "Move labs",
            "Reduce commuter emissions while maintaining flexible schedules for evening students",
        ],
        answer="Reduce commuter emissions while maintaining flexible schedules for evening students",
    )
    assert not v_len.passed

    # 2. Blatant non-word distractor
    v_nw = check_mcq(
        question="_____ the rain, the field survey continued.",
        choices=["Despite", "Although", "Despite of", "Whereas"],
        answer="Despite",
    )
    assert not v_nw.passed

    # 3. Fake MCQ Complete the Words
    v_ct = check_mcq(
        question="Complete the word: susta______.",
        choices=["sustainable", "sustain", "sustained", "sustaining"],
        answer="sustainable",
        task_type="Complete the Words",
    )
    assert not v_ct.passed

    # 4. Non-ETS C-Test split (3+5 instead of 4+4 for 8-letter 'evidence')
    v_split = check_ctest_blank(
        prefix="evi",
        answer="evidence",
        sentence="Lasting progress relies on reliable evi_____.",
    )
    assert not v_split.passed
    assert check_ctest_blank(
        prefix="evid",
        answer="evidence",
        sentence="Lasting progress relies on reliable evid____.",
    ).passed


def test_backend_generators_enforce_gate_and_honest_blind_flag(tmp_path: Path) -> None:
    client = _make_client(tmp_path)

    # Content generator offline must stage pending_review with blind_check_passed=False
    unit = client.post(
        "/v1/content/generate-unit",
        json={
            "cefr_level": "B2",
            "domain": "grammar",
            "subskill_key": "b2_contrast",
            "topic_title": "Contrast Connectors",
        },
    ).json()
    assert unit["status"] == "pending_review"
    assert unit["blind_check_passed"] is False
    for ex in unit["payload"]["exercises"]:
        assert check_mcq(
            question=ex["prompt"],
            choices=ex["choices"],
            answer=ex["correct_answer"],
        ).passed

    # Exam designer offline must stage pending_review with blind_check_passed=False & pass quality gate
    exam = client.post(
        "/v1/exam/design",
        json={"domain": "reading", "cefr_level": "B2", "topic": "Hybrid Seminars"},
    ).json()
    assert exam["status"] == "pending_review"
    p = exam["payload"]
    assert check_mcq(
        question=p["question"],
        choices=p["choices"],
        answer=p["answer"],
        support_text=p["prompt_body"],
        task_type=p["task_type"],
    ).passed

    reviews = client.get("/v1/content/reviews?status_filter=pending_review").json()
    exam_row = next(r for r in reviews["items"] if r["id"] == exam["exam_id"])
    assert exam_row["blind_check_passed"] is False

    # Topic studio offline pack must pass unified quality gate
    studio = client.post(
        "/v1/studio/transform",
        json={"raw_input": "Urban wetland restoration", "cefr_level": "B2"},
    ).json()
    assert studio["quality_gate_passed"] is True
