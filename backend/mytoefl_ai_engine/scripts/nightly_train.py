"""
MYTOEFL AI ENGINE — Scheduled Nightly Learning Job.
Run via cron / Windows Task Scheduler / Docker worker:
    python scripts/nightly_train.py

1. Audits Elo/IRT exercise calibrations and prints flagged anomalies.
2. Trains a candidate adaptive ranker model on unseen chronological holdout (20%).
3. Promotes the new model version ONLY if holdout MSE strictly improves.
4. Reports validated SFT JSONL dataset readiness count.
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

BACKEND_ROOT = Path(__file__).resolve().parents[1]
if str(BACKEND_ROOT) not in sys.path:
    sys.path.insert(0, str(BACKEND_ROOT))

from app.config import get_settings
from app.db.models import create_session_factory
from app.services.learning_pipeline import LearningPipelineService


def main() -> None:
    settings = get_settings()
    session_factory = create_session_factory(settings.database_url)
    pipeline = LearningPipelineService()

    with session_factory() as db:
        anomalies = pipeline.list_calibrations(db, anomalies_only=True)
        train_res = pipeline.train_ranker_model(db, min_samples=10)
        export_res = pipeline.export_validated_jsonl(db, limit=2000)

    report = {
        "database_url": settings.database_url,
        "anomalous_exercises_flagged": len(anomalies),
        "training_result": train_res,
        "validated_sft_examples": export_res["count"],
        "ready_for_llm_finetuning": export_res["ready_for_llm_finetuning"],
    }
    print(json.dumps(report, indent=2, ensure_ascii=False))


if __name__ == "__main__":
    main()
