"""Service 4: Exam Designer — Versioned ETS TOEFL iBT 2026 spec-enforced generator."""

from __future__ import annotations

import json
import time
from typing import Any

from sqlalchemy.orm import Session

from app.db.models import ContentQualityReview
from app.providers.llm_provider import ProviderRegistry, extract_json_object
from app.services.item_quality_gate import check_mcq, shuffle_mcq_choices

TOEFL_2026_SPEC = {
    "version": "ETS_TOEFL_iBT_2026_01",
    "scale": "1.0 to 6.0 in 0.5 increments (CEFR aligned)",
    "sections": {
        "reading": {"adaptive_stages": 2, "tasks": ["Complete the Words", "Read in Daily Life", "Read an Academic Passage"]},
        "listening": {"adaptive_stages": 2, "tasks": ["Listen and Choose a Response", "Announcement", "Conversation", "Academic Talk"]},
        "writing": {"adaptive_stages": 1, "tasks": ["Build a Sentence", "Write an Email", "Write for an Academic Discussion"]},
        "speaking": {"adaptive_stages": 1, "tasks": ["Listen and Repeat", "Take an Interview"]},
    },
}


class ExamDesignerService:
    def __init__(self, llm: ProviderRegistry) -> None:
        self.llm = llm

    def design_mini_exam(
        self,
        db: Session,
        *,
        domain: str,
        cefr_level: str,
        topic: str = "University & Science",
    ) -> dict[str, Any]:
        exam_id = f"exam-{domain}-{int(time.time() * 1000)}"
        spec = TOEFL_2026_SPEC["sections"].get(domain, TOEFL_2026_SPEC["sections"]["reading"])
        payload: dict[str, Any] | None = None
        provider = "offline_deterministic"

        res = self.llm.generate(
            system_prompt=(
                f"You are MYTOEFL Exam Designer strictly enforcing {TOEFL_2026_SPEC['version']} "
                f"(scale {TOEFL_2026_SPEC['scale']}). Never copy copyrighted ETS passages."
            ),
            user_prompt=(
                f"Design an original {domain} TOEFL 2026 mini-test ({cefr_level}) on '{topic}' "
                f"using task types {spec['tasks']}. Return JSON with title, task_type, prompt_body, "
                "question, choices (4), answer, explanation_fr."
            ),
            temperature=0.4,
        )
        if res:
            parsed = extract_json_object(res.text)
            if parsed and parsed.get("title") and parsed.get("question"):
                verdict = check_mcq(
                    question=str(parsed.get("question", "")),
                    choices=parsed.get("choices") or [],
                    answer=str(parsed.get("answer", "")),
                    support_text=str(parsed.get("prompt_body", "")),
                    task_type=str(parsed.get("task_type", "")),
                )
                if verdict.passed:
                    payload = parsed
                    provider = res.provider

        if payload is None:
            payload = {
                "title": f"Mini-Test {domain.title()} 2026 — {topic}",
                "task_type": (
                    spec["tasks"][1]
                    if domain == "reading" and len(spec["tasks"]) > 1
                    else spec["tasks"][0]
                ),
                "spec_version": TOEFL_2026_SPEC["version"],
                "prompt_body": (
                    "Universities increasingly offer hybrid seminars combining recorded lectures "
                    "with live small-group discussions to support diverse student schedules."
                ),
                "question": "Why are universities adopting hybrid seminars according to the text?",
                "choices": [
                    "To shift laboratory workshops onto evening weekend schedules",
                    "To support varied student schedules alongside live discussions",
                    "To replace faculty office hours with recorded video tutorials",
                    "To expand enrollment across introductory undergraduate courses",
                ],
                "answer": "To support varied student schedules alongside live discussions",
                "explanation_fr": "Le texte indique que le format hybride répond à des emplois du temps variés tout en gardant des discussions en direct.",
            }

        payload = shuffle_mcq_choices(payload)
        final_verdict = check_mcq(
            question=str(payload.get("question", "")),
            choices=payload.get("choices") or [],
            answer=str(payload.get("answer", "")),
            support_text=str(payload.get("prompt_body", "")),
            task_type=str(payload.get("task_type", "")),
        )

        review = ContentQualityReview(
            id=exam_id,
            content_type="exam",
            cefr_level=cefr_level,
            domain=domain,
            title=payload["title"],
            payload_json=json.dumps(payload, ensure_ascii=False),
            generator_provider=provider,
            verifier_provider="psychometric_gate_2026",
            quality_score=0.84 if final_verdict.passed else 0.50,
            blind_check_passed=False,
            notes=(
                f"Conforme au référentiel {TOEFL_2026_SPEC['version']}. "
                f"{final_verdict.summary_fr} Relecture humaine requise avant publication."
            ),
            status="pending_review",
        )
        db.add(review)
        db.commit()
        return {"exam_id": exam_id, "status": "pending_review", "payload": payload}
