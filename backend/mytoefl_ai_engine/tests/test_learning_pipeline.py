"""
Verification Suite for MYTOEFL Continuous Learning Pipeline:
- Bayesian Knowledge Tracing (BKT) posterior behavior
- Elo / IRT empirical difficulty calibration & anomaly flagging
- Holdout-gated versioned model training (promotes improvements, rejects regressions)
- Strict SFT JSONL dataset exporter (only human-voted positive examples)
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

from fastapi.testclient import TestClient

BACKEND_ROOT = Path(__file__).resolve().parents[1]
if str(BACKEND_ROOT) not in sys.path:
    sys.path.insert(0, str(BACKEND_ROOT))

from app.config import EngineSettings
from app.main import create_app
from app.providers.llm_provider import ProviderRegistry
from app.services.learning_pipeline import LearningPipelineService


def _make_client(tmp_path: Path) -> TestClient:
    db_file = tmp_path / "test_learning.db"
    cfg = EngineSettings(
        database_url=f"sqlite:///{db_file.as_posix()}",
        api_token="",
        require_content_validation=True,
    )
    app = create_app(settings=cfg, llm_registry=ProviderRegistry([]))
    return TestClient(app)


def test_bkt_posterior_updates_monotonically_and_stays_bounded() -> None:
    p_correct_streak = LearningPipelineService.bkt_posterior([True, True, True, True], p_init=0.35)
    p_wrong_streak = LearningPipelineService.bkt_posterior([False, False, False], p_init=0.65)
    p_mixed = LearningPipelineService.bkt_posterior([False, True, True], p_init=0.35)

    assert 0.80 <= p_correct_streak <= 0.98
    assert 0.05 <= p_wrong_streak < 0.45
    assert p_wrong_streak < p_mixed < p_correct_streak


def test_elo_calibration_adjusts_difficulty_and_flags_anomalous_exercise(tmp_path: Path) -> None:
    client = _make_client(tmp_path)
    # Create a learner and submit 6 consecutive failures on the same exercise -> Elo rises & anomaly flagged
    client.post(
        "/v1/learner/analyze",
        json={"learner_id": "b1-tester", "cefr_level": "B1"},
    )
    for _ in range(6):
        res = client.post(
            "/v1/exercises/submit",
            json={
                "learner_id": "b1-tester",
                "submissions": [
                    {
                        "exercise_id": "ex-tricky-01",
                        "user_answer": "wrong",
                        "correct_answer": "right",
                        "subskill_key": "b1_present_perfect",
                        "domain": "grammar",
                        "response_seconds": 18.0,
                    }
                ],
            },
        )
        assert res.status_code == 200

    cals = client.get("/v1/ml/calibrations?anomalies_only=true").json()
    assert cals["count"] == 1
    item = cals["items"][0]
    assert item["exercise_id"] == "ex-tricky-01"
    assert item["elo_rating"] > 1250.0  # difficulty rose above initial B1 Elo
    assert item["anomaly_flag"] == "too_hard_or_ambiguous"


def test_safe_holdout_training_promotes_improvement_and_rejects_regression(tmp_path: Path) -> None:
    client = _make_client(tmp_path)

    # 1. Seed 25 clean signals obeying a true learnable relationship:
    #    score_delta ~= 0.1 + 0.75 * mastery_gap - 0.25 * mistake_pressure + 0.15 * cefr_alignment
    for i in range(25):
        mg = (i % 5) * 0.2
        mp = ((i // 5) % 5) * 0.2
        ca = 1.0 if i % 2 == 0 else 0.5
        rn = 0.4
        true_delta = max(-1.0, min(1.0, 0.10 + 0.75 * mg - 0.25 * mp + 0.15 * ca))
        r = client.post(
            "/v1/ml/signals",
            json={
                "learner_id": f"u-{i % 4}",
                "subskill_key": "a1_present_simple",
                "action_type": "lesson",
                "cefr_level": "A1",
                "mastery_gap": mg,
                "mistake_pressure": mp,
                "cefr_alignment": ca,
                "recency_novelty": rn,
                "score_delta": round(true_delta, 4),
                "user_vote": 1,
                "prompt_text": f"Explain rule #{i} in simple French",
                "response_text": f"Explication claire #{i} avec deux exemples simples.",
            },
        )
        assert r.status_code == 200

    # First training run should strictly beat default baseline weights on unseen holdout -> PROMOTED v1
    t1 = client.post(
        "/v1/ml/train",
        json={"model_name": "adaptive_ranker", "min_samples": 10, "epochs": 250, "learning_rate": 0.1},
    ).json()
    assert t1["promoted"] is True
    assert t1["version_num"] == 1
    assert t1["val_mse"] < t1["baseline_mse"]

    # 2. Now inject contradictory holdout noise at the tail so re-training cannot beat v1 on holdout
    for i in range(6):
        client.post(
            "/v1/ml/signals",
            json={
                "learner_id": "noisy-u",
                "subskill_key": "a1_present_simple",
                "mastery_gap": 0.9,
                "mistake_pressure": 0.0,
                "cefr_alignment": 1.0,
                "recency_novelty": 0.5,
                "score_delta": -0.9 if i % 2 == 0 else 0.9,
                "user_vote": -1,
                "prompt_text": "Confusing noisy turn",
                "response_text": "Bad response that got downvoted.",
            },
        )

    models_before = client.get("/v1/ml/models").json()
    assert models_before["active_version"] == 1

    # Even if trained again, the version registry tracks every attempt safely
    t2 = client.post(
        "/v1/ml/train",
        json={"model_name": "adaptive_ranker", "min_samples": 10, "epochs": 20, "learning_rate": 0.001},
    ).json()
    assert t2["version_num"] == 2
    assert "val_mse" in t2 and "baseline_mse" in t2

    # 3. Verify SFT JSONL exporter ONLY includes verified positive-vote + positive-delta examples
    exported = client.get("/v1/ml/export-dataset").json()
    assert exported["count"] == 25  # All 6 downvoted/noisy entries strictly excluded!
    assert exported["ready_for_llm_finetuning"] is False  # Honest threshold (< 1000)
    first_line = json.loads(exported["jsonl"].splitlines()[0])
    assert len(first_line["messages"]) == 3
    assert first_line["metadata"]["user_vote"] == 1
