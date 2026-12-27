"""
MYTOEFL Intelligence — Specialist #6: Learning Agent (Python)

Combine LearnerAnalyst + AdaptiveContentRanker pour décider le plan de
production nocturne équilibré (50 % lacunes personnelles + 50 % richesse bibliothèque A2–C1).
"""

from __future__ import annotations

from ml.content_ranker import AdaptiveContentRanker, ContentCandidate
from schemas.models import MasteryProfileReport

CEFR_ORDER = {"A2": 1, "B1": 2, "B2": 3, "C1": 4, "C2": 5}


class LearningAgent:
    def __init__(self, ranker: AdaptiveContentRanker | None = None) -> None:
        self.ranker = ranker or AdaptiveContentRanker()

    def plan_nightly_generation(self, report: MasteryProfileReport) -> dict[str, object]:
        u_rank = CEFR_ORDER.get(report.estimated_cefr, 2)
        candidates: list[ContentCandidate] = []
        for dom in report.domains:
            for s in dom.subskills:
                s_rank = CEFR_ORDER.get(s.cefr_level, 2)
                alignment = max(0.2, 1.0 - abs(s_rank - u_rank) * 0.3)
                candidates.append(
                    ContentCandidate(
                        subskill_key=s.subskill_key,
                        domain=s.domain,
                        cefr_level=s.cefr_level,
                        mastery_gap=(100.0 - s.mastery_pct) / 100.0,
                        mistake_pressure=min(1.0, s.active_mistakes / 4.0),
                        quality_score=0.90,
                        cefr_alignment=alignment,
                        recency_novelty=1.0 if s.attempts == 0 else 0.55,
                    )
                )

        ranked = self.ranker.rank(candidates)
        top_courses = [
            {
                "subskill_key": c.subskill_key,
                "domain": c.domain,
                "cefr_level": c.cefr_level,
                "rank_score": score,
            }
            for c, score in ranked[:2]
        ]

        weakest_dom = min(report.domains, key=lambda d: d.mastery_pct)
        return {
            "priority_courses": top_courses,
            "exam_pack_target": {
                "cefr_level": report.estimated_cefr if report.estimated_cefr != "C2" else "C1",
                "focus_domain": weakest_dom.domain,
            },
        }
