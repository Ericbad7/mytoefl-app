"""
MYTOEFL Intelligence — Specialist #3: Content Designer (Python)

Conçoit un cours structuré A2–C1 aligné TOEFL 2026 pour une sous-compétence,
applique les barrières de contrôle (structure Pydantic + solveur aveugle indépendant),
et dépose le cours en `pending_review` dans ReviewQueueStore (Autonome avec validation).
"""

from __future__ import annotations

import datetime as dt
import json
from pathlib import Path
from typing import Any

import yaml

from agents.teacher_agent import TeacherAgent
from schemas.models import ReviewQueueItem
from storage.review_queue import ReviewQueueStore

CURRICULUM_PATH = Path(__file__).resolve().parent.parent / "config" / "curriculum_2026.yaml"


class ContentDesigner:
    def __init__(
        self,
        curriculum_path: Path = CURRICULUM_PATH,
        queue_store: ReviewQueueStore | None = None,
    ) -> None:
        self.curriculum = yaml.safe_load(curriculum_path.read_text(encoding="utf-8"))
        self.teacher = TeacherAgent()
        self.queue = queue_store or ReviewQueueStore()

    def _find_subskill(self, subskill_key: str) -> tuple[str, dict[str, Any]]:
        for dom_key, dom_cfg in self.curriculum["domains"].items():
            for sub in dom_cfg["subskills"]:
                if sub["key"] == subskill_key:
                    return dom_key, sub
        raise ValueError(f"Sous-compétence inconnue : {subskill_key}")

    def _validate_structure(self, course: dict[str, Any]) -> tuple[bool, str]:
        if len(str(course.get("title", "")).strip()) < 5:
            return False, "Titre trop court"
        if len(str(course.get("rule_fr", "")).strip()) < 30:
            return False, "Règle FR trop courte"
        quiz = course.get("quiz")
        if not isinstance(quiz, list) or len(quiz) < 3:
            return False, "Au moins 3 questions requises"
        for idx, q in enumerate(quiz):
            choices = q.get("choices")
            ans = str(q.get("answer", "")).strip()
            if not isinstance(choices, list) or len(choices) != 4:
                return False, f"Question {idx + 1} sans 4 choix"
            clean_choices = [str(c).strip() for c in choices]
            if len(set(clean_choices)) != 4 or ans not in clean_choices:
                return False, f"Réponse invalide ou choix dupliqués sur Q{idx + 1}"
        return True, "OK"

    def _blind_verify_quiz(self, quiz: list[dict[str, Any]]) -> tuple[bool, float, str]:
        blind_items = [
            {"index": i, "question": q["question"], "choices": q["choices"]}
            for i, q in enumerate(quiz)
        ]
        expected = [str(q["answer"]).strip().lower() for q in quiz]
        prompt = (
            "Solve these TOEFL multiple-choice questions independently.\n"
            "Return ONLY a JSON array of exact chosen answer strings in order.\n"
            f"Questions:\n{json.dumps(blind_items, ensure_ascii=False)}"
        )
        solved = self.teacher.call_gemini_json(prompt)
        if not isinstance(solved, list):
            return False, 0.80, "Solveur aveugle non exécuté (GEMINI_API_KEY absente ou indisponible)."
        matches = sum(
            1
            for i in range(min(len(expected), len(solved)))
            if str(solved[i]).strip().lower() == expected[i]
        )
        passed = matches == len(expected)
        score = round(0.65 + (matches / max(1, len(expected))) * 0.32, 2)
        note = (
            f"Contrôle aveugle OK ({matches}/{len(expected)})."
            if passed
            else f"Divergence détectée ({matches}/{len(expected)}) — vérification humaine requise."
        )
        return passed, score, note

    def design_and_stage_course(
        self,
        subskill_key: str,
        cefr_override: str | None = None,
    ) -> ReviewQueueItem:
        domain, sub = self._find_subskill(subskill_key)
        cefr = cefr_override or sub["cefr"]
        target_band = {"A2": 3.0, "B1": 3.5, "B2": 4.5, "C1": 5.5}.get(cefr, 4.5)
        now = dt.datetime.now(dt.timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z")
        stamp = dt.datetime.now(dt.timezone.utc).strftime("%Y%m%d%H%M%S")
        course_id = f"gen-{subskill_key}-{stamp}"

        prompt = self.teacher.build_explanation_prompt(
            subskill_key=subskill_key,
            label_fr=sub["label_fr"],
            domain=domain,
            cefr_level=cefr,
            target_band=target_band,
        )
        generated = self.teacher.call_gemini_json(prompt)
        if not isinstance(generated, dict):
            generated = {
                "title": f"Atelier ciblé : {sub['label_fr']}",
                "duration_min": 8,
                "summary": f"Cours structuré {cefr} sur {sub['label_fr']}.",
                "objectives": [
                    f"Maîtriser {sub['label_fr']} au format TOEFL 2026",
                    "Éviter les pièges francophones fréquents",
                ],
                "prerequisites": sub.get("prerequisites", []),
                "rule_fr": (
                    f"Ce cours cible « {sub['label_fr']} » (niveau {cefr}). "
                    "Identifie toujours la structure grammaticale ou logique avant de répondre, "
                    "vérifie la ponctuation et relis le sens global de la phrase."
                ),
                "examples_en": [
                    "Although the seminar was demanding, every student contributed thoughtful insights.",
                    "Despite the tight schedule, the research team delivered accurate results.",
                    "Furthermore, clear transitions help elevate writing responses to band 5/6.",
                ],
                "toefl_trap": "Ne traduis pas mot à mot depuis le français ; vérifie toujours le type de complément attendu.",
                "quiz": [
                    {
                        "question": "_____ the rain, the campus orientation continued outdoors.",
                        "choices": ["Although", "Despite", "However", "Whereas"],
                        "answer": "Despite",
                        "explanation": "Devant un groupe nominal ('the rain'), on utilise 'Despite'.",
                    },
                    {
                        "question": "She has worked in the biology lab _____ three semesters.",
                        "choices": ["since", "for", "during", "ago"],
                        "answer": "for",
                        "explanation": "Devant une durée ('three semesters'), on emploie 'for'.",
                    },
                    {
                        "question": "Not only _____ clear data, but the report also proposes practical solutions.",
                        "choices": [
                            "it provides",
                            "does it provide",
                            "it does provide",
                            "provides it",
                        ],
                        "answer": "does it provide",
                        "explanation": "Inversion obligatoire après 'Not only' en début de phrase.",
                    },
                ],
            }

        generated["id"] = course_id
        generated["level"] = cefr
        generated["target_band"] = target_band
        generated["skill"] = domain
        generated["subskill_key"] = subskill_key

        valid, reason = self._validate_structure(generated)
        if not valid:
            raise ValueError(f"Cours invalide : {reason}")

        blind_ok, score, notes = self._blind_verify_quiz(generated["quiz"])

        item = ReviewQueueItem(
            id=course_id,
            item_type="course",
            domain=domain,
            cefr_level=cefr,
            title=str(generated["title"]),
            payload=generated,
            evaluator_score=score,
            blind_check_passed=blind_ok,
            evaluator_notes=notes,
            status="pending_review",
            created_at=now,
        )
        self.queue.stage_item(item)
        return item
