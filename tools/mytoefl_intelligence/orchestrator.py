"""
MYTOEFL Intelligence — Orchestrateur Nocturne (Phase 6)

Boucle complète en mode "Autonome avec validation" :
1. LearnerAnalyst -> évalue les 6 domaines × 24 sous-compétences
2. LearningAgent + AdaptiveContentRanker -> choisit les cours et épreuves prioritaires
3. ContentDesigner -> crée les cours ciblés + contrôle aveugle -> pending_review
4. ExamDesigner + EvaluatorAgent -> crée le pack d'épreuves TOEFL 2026 + contrôle aveugle -> pending_review
5. Publish (après validation humaine) -> génère dist/intelligence_bundle_<v>.json + dist/manifest.json
"""

from __future__ import annotations

import datetime as dt
import hashlib
import json
from pathlib import Path
from typing import Any

from agents.content_designer import ContentDesigner
from agents.exam_designer import ExamDesigner
from agents.learner_analyst import LearnerAnalyst
from agents.learning_agent import LearningAgent
from storage.review_queue import ReviewQueueStore

ROOT = Path(__file__).resolve().parent
DEFAULT_DIST = ROOT / "dist"


class MyToeflOrchestrator:
    def __init__(self, queue_store: ReviewQueueStore | None = None) -> None:
        self.queue = queue_store or ReviewQueueStore()
        self.analyst = LearnerAnalyst()
        self.learning_agent = LearningAgent()
        self.content_designer = ContentDesigner(queue_store=self.queue)
        self.exam_designer = ExamDesigner(queue_store=self.queue)

    def run_nightly_cycle(self, backup_data: dict[str, Any]) -> dict[str, Any]:
        profile_report = self.analyst.analyze_backup(backup_data)
        plan = self.learning_agent.plan_nightly_generation(profile_report)

        staged_courses = []
        for target in plan["priority_courses"]:  # type: ignore[index]
            item = self.content_designer.design_and_stage_course(
                subskill_key=target["subskill_key"],
                cefr_override=target["cefr_level"],
            )
            staged_courses.append(item.id)

        exam_cfg = plan["exam_pack_target"]  # type: ignore[index]
        staged_exams = self.exam_designer.design_and_stage_exam_pack(
            cefr_level=exam_cfg["cefr_level"],
            focus_domain=exam_cfg["focus_domain"],
        )

        return {
            "status": "staged_for_validation",
            "autonomy_mode": "autonomous_with_validation",
            "estimated_cefr": profile_report.estimated_cefr,
            "staged_course_ids": staged_courses,
            "staged_exam_ids": [e.id for e in staged_exams],
            "queue_summary": self.queue.summary(),
        }

    def publish_approved_bundle(
        self,
        out_dir: Path = DEFAULT_DIST,
        public_base_url: str = "",
    ) -> dict[str, Any]:
        approved = [i for i in self.queue.load_all() if i.status == "approved"]
        courses = [i.payload for i in approved if i.item_type == "course"]
        exams = [i.payload for i in approved if i.item_type in {"reading", "listening", "writing", "speaking"}]

        now = dt.datetime.now(dt.timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z")
        version = dt.datetime.now(dt.timezone.utc).strftime("%Y.%m.%d.%H%M")
        out_dir.mkdir(parents=True, exist_ok=True)

        bundle_name = f"intelligence_bundle_{version}.json"
        bundle_payload = {
            "schema": "toefl_resources_v1",
            "bundle_version": f"intel-{version}",
            "published_at": now,
            "sources": [],
            "documents": [],
            "approved_courses": courses,
            "approved_exam_items": exams,
        }
        bundle_bytes = json.dumps(bundle_payload, ensure_ascii=False, indent=2).encode("utf-8")
        (out_dir / bundle_name).write_bytes(bundle_bytes)

        manifest = {
            "schema": "toefl_resources_v1",
            "bundle_version": f"intel-{version}",
            "published_at": now,
            "bundle_url": f"{public_base_url.rstrip('/')}/{bundle_name}" if public_base_url else bundle_name,
            "sha256": hashlib.sha256(bundle_bytes).hexdigest(),
            "approved_courses_count": len(courses),
            "approved_exam_items_count": len(exams),
        }
        (out_dir / "manifest.json").write_text(
            json.dumps(manifest, ensure_ascii=False, indent=2),
            encoding="utf-8",
        )
        return manifest
