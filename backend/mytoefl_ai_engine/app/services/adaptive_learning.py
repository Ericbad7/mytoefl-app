"""
Service 6: Adaptive Learning — Translates LearnerSnapshot + pending MistakeLog +
exam deadline (J-XX) into a prioritized, prerequisite-aware daily StudyPlan.
"""

from __future__ import annotations

import json
from datetime import datetime, timezone
from typing import Any

from sqlalchemy.orm import Session

from app.db.models import LearnerProfile, MistakeLog, StudyPlan
from app.services.learner_intelligence import CEFR_ORDER, LearnerSnapshot


class AdaptiveLearningService:
    """Deterministic pedagogical planner: prioritizes mistakes & prerequisites first."""

    def generate_study_plan(
        self,
        db: Session,
        *,
        snapshot: LearnerSnapshot,
        daily_minutes: int | None = None,
        exam_date_iso: str | None = None,
    ) -> dict[str, Any]:
        profile = db.get(LearnerProfile, snapshot.learner_id)
        minutes = daily_minutes or (profile.daily_minutes if profile else 45)
        exam_iso = exam_date_iso if exam_date_iso is not None else (profile.exam_date_iso if profile else "")

        today_str = datetime.now(timezone.utc).strftime("%Y-%m-%d")
        phase_code, days_left = self._resolve_phase(snapshot.cefr_level, exam_iso)

        # Query unresolved mistakes ordered by most recent / lowest mastery
        mistakes = (
            db.query(MistakeLog)
            .filter(
                MistakeLog.learner_id == snapshot.learner_id,
                MistakeLog.mastery_level < 3,
            )
            .order_by(MistakeLog.mastery_level.asc(), MistakeLog.created_at.desc())
            .limit(8)
            .all()
        )

        items: list[dict[str, Any]] = []
        used_minutes = 0

        # 1. Spaced-repetition mistake remediation ALWAYS comes first when mistakes exist
        if mistakes:
            top_subskills = list(dict.fromkeys(m.subskill_key for m in mistakes))[:2]
            m_dur = min(15, max(8, len(mistakes) * 3))
            items.append(
                {
                    "id": f"plan-mistakes-{today_str}",
                    "type": "mistake_review",
                    "domain": mistakes[0].domain,
                    "subskill_key": mistakes[0].subskill_key,
                    "title": f"Révision ciblée ({len(mistakes)} erreur(s) à corriger)",
                    "subtitle_fr": f"Notions ciblées : {', '.join(top_subskills)}",
                    "duration_min": m_dur,
                    "priority": 1,
                }
            )
            used_minutes += m_dur

        # 2. Core lesson on weakest prerequisite-checked subskill
        weakest = snapshot.weakest_subskill
        l_dur = 12 if snapshot.cefr_level in ("Pré-A1", "A1") else 15
        items.append(
            {
                "id": f"plan-lesson-{weakest['key']}",
                "type": "lesson",
                "domain": weakest["domain"],
                "subskill_key": weakest["key"],
                "title": f"Leçon prioritaire : {weakest['label_fr']}",
                "subtitle_fr": f"Maîtrise actuelle {weakest['mastery_pct']:.0f} % ({weakest['cefr']})",
                "duration_min": l_dur,
                "priority": 2,
            }
        )
        used_minutes += l_dur

        # 3. Progressive 5-exercise drill on the same target subskill (learn -> apply!)
        d_dur = 10
        items.append(
            {
                "id": f"plan-drill-{weakest['key']}",
                "type": "exercise_set",
                "domain": weakest["domain"],
                "subskill_key": weakest["key"],
                "title": f"5 exercices progressifs — {weakest['label_fr']}",
                "subtitle_fr": "Objectif de validation : 4/5 (80 %) pour débloquer l'étape suivante.",
                "duration_min": d_dur,
                "priority": 3,
            }
        )
        used_minutes += d_dur

        # 4. Fill remaining budget according to phase & CEFR level (no premature TOEFL exams for Pré-A1/A1!)
        user_rank = CEFR_ORDER.get(snapshot.cefr_level, 1)
        remaining = max(0, minutes - used_minutes)
        if remaining >= 8:
            if user_rank <= 1:
                items.append(
                    {
                        "id": f"plan-phonetics-{today_str}",
                        "type": "listening_foundation",
                        "domain": "listening",
                        "subskill_key": "pre_a1_phonetics",
                        "title": "Écoute & prononciation de base (voix lente)",
                        "subtitle_fr": "Répéter 5 phrases courtes du quotidien pour ancrer l'oreille.",
                        "duration_min": min(12, remaining),
                        "priority": 4,
                    }
                )
            elif phase_code in ("intensive", "taper"):
                items.append(
                    {
                        "id": f"plan-toefl-{snapshot.priority_domain}",
                        "type": "toefl_timed_drill",
                        "domain": snapshot.priority_domain,
                        "subskill_key": weakest["key"],
                        "title": f"Épreuve chronométrée TOEFL 2026 — {snapshot.priority_domain.title()}",
                        "subtitle_fr": (
                            f"Phase {phase_code.upper()}"
                            + (f" (J-{days_left})" if days_left is not None else "")
                        ),
                        "duration_min": min(20, remaining),
                        "priority": 4,
                    }
                )
            else:
                # Pick second weakest distinct domain to alternate skills
                sorted_domains = sorted(
                    snapshot.domain_mastery.items(), key=lambda kv: kv[1]
                )
                second_domain = (
                    sorted_domains[1][0]
                    if len(sorted_domains) > 1 and sorted_domains[0][0] == weakest["domain"]
                    else sorted_domains[0][0]
                )
                items.append(
                    {
                        "id": f"plan-alt-{second_domain}",
                        "type": "skill_practice",
                        "domain": second_domain,
                        "subskill_key": weakest["key"],
                        "title": f"Consolidation {second_domain.title()} ({snapshot.cefr_level})",
                        "subtitle_fr": "Alternance active pour équilibrer tes 4 compétences.",
                        "duration_min": min(15, remaining),
                        "priority": 4,
                    }
                )

        rationale_fr = (
            f"Programme adapté ({phase_code}) pour {snapshot.name} ({snapshot.cefr_level}) : "
            + (
                f"{len(mistakes)} erreur(s) récente(s) intégrée(s) en priorité, "
                if mistakes
                else "aucune erreur en retard, "
            )
            + f"suivi de la notion clé « {weakest['label_fr']} »."
        )

        plan_row = StudyPlan(
            learner_id=snapshot.learner_id,
            plan_date=today_str,
            phase_code=phase_code,
            items_json=json.dumps(items, ensure_ascii=False),
            rationale_fr=rationale_fr,
        )
        db.add(plan_row)
        db.commit()
        db.refresh(plan_row)

        return {
            "plan_id": plan_row.id,
            "plan_date": today_str,
            "phase_code": phase_code,
            "days_to_exam": days_left,
            "total_minutes": sum(i["duration_min"] for i in items),
            "rationale_fr": rationale_fr,
            "items": items,
        }

    @staticmethod
    def _resolve_phase(cefr_level: str, exam_date_iso: str) -> tuple[str, int | None]:
        days_left: int | None = None
        if exam_date_iso.strip():
            try:
                target = datetime.fromisoformat(exam_date_iso.strip()[:10]).replace(tzinfo=timezone.utc)
                days_left = max(0, (target - datetime.now(timezone.utc)).days)
            except ValueError:
                days_left = None

        if cefr_level in ("Pré-A1", "A1"):
            return "foundations", days_left
        if days_left is not None:
            if days_left <= 7:
                return "taper", days_left
            if days_left <= 30:
                return "intensive", days_left
            if days_left <= 60:
                return "consolidation", days_left
        return ("consolidation" if cefr_level in ("A2", "B1") else "intensive"), days_left
