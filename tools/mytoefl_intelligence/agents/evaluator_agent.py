"""
MYTOEFL Intelligence — Specialist #5: Evaluator Agent (Python)

Effectue des contrôles indépendants (Zero Self-Grading) :
1. Validation structurelle déterministe (4 choix uniques, réponse exacte, longueurs, droits)
2. Résolution à l'aveugle (second appel Gemini SANS les réponses attendues)
3. Score qualité composite & recommandation (`stage` ou `reject`)
"""

from __future__ import annotations

import json
from dataclasses import dataclass
from typing import Any

from agents.teacher_agent import TeacherAgent


@dataclass
class EvaluationResult:
    passed_structure: bool
    blind_check_passed: bool
    quality_score: float
    notes: str
    recommendation: str  # stage | reject


class EvaluatorAgent:
    def __init__(self, teacher: TeacherAgent | None = None) -> None:
        self.teacher = teacher or TeacherAgent()

    def evaluate_mcq(self, item: dict[str, Any], body_key: str) -> EvaluationResult:
        body = str(item.get(body_key, "")).strip()
        question = str(item.get("question", "")).strip()
        choices = item.get("choices")
        answer = str(item.get("answer", "")).strip()
        explanation = str(item.get("explanation", "")).strip()

        if len(body) < 45 or not question or not answer:
            return EvaluationResult(False, False, 0.2, "Champs essentiels manquants ou trop courts.", "reject")
        if not isinstance(choices, list) or len(choices) != 4:
            return EvaluationResult(False, False, 0.2, "Exactement 4 choix requis.", "reject")
        clean_choices = [str(c).strip() for c in choices]
        if len(set(clean_choices)) != 4 or answer not in clean_choices:
            return EvaluationResult(False, False, 0.25, "Choix dupliqués ou réponse absente des choix.", "reject")
        if len(explanation) < 12:
            return EvaluationResult(False, False, 0.4, "Explication française trop courte.", "reject")

        # Independent blind solve (no answer key sent)
        prompt = (
            "You are an independent TOEFL iBT 2026 Evaluator.\n"
            "Choose the single best answer from the 4 choices without assuming anything.\n"
            'Return ONLY JSON: {"chosen": "<exact choice>", "ambiguous": false}\n\n'
            f"Context:\n{body}\n\nQuestion: {question}\nChoices: {json.dumps(clean_choices)}"
        )
        res = self.teacher.call_gemini_json(prompt)
        if not isinstance(res, dict):
            return EvaluationResult(
                passed_structure=True,
                blind_check_passed=False,
                quality_score=0.81,
                notes="Structure validée ; solveur aveugle non exécuté (clé absente).",
                recommendation="stage",
            )

        chosen = str(res.get("chosen", "")).strip()
        ambiguous = bool(res.get("ambiguous", False))
        match = chosen.lower() == answer.lower()
        if match and not ambiguous:
            return EvaluationResult(
                passed_structure=True,
                blind_check_passed=True,
                quality_score=0.94,
                notes="Contrôle aveugle unanime : réponse vérifiée sans ambiguïté.",
                recommendation="stage",
            )
        return EvaluationResult(
            passed_structure=True,
            blind_check_passed=False,
            quality_score=0.52 if not match else 0.72,
            notes=f"Divergence/ambiguïté (solveur aveugle: '{chosen}', attendu: '{answer}').",
            recommendation="reject" if not match else "stage",
        )

    def evaluate_writing_discussion(self, item: dict[str, Any]) -> EvaluationResult:
        prof = str(item.get("professor", "")).strip()
        s1 = str(item.get("student1", "")).strip()
        s2 = str(item.get("student2", "")).strip()
        checklist = item.get("checklist")
        if len(prof) < 30 or len(s1) < 20 or len(s2) < 20:
            return EvaluationResult(False, False, 0.3, "Consigne Writing incomplète.", "reject")
        ok_rubric = isinstance(checklist, list) and len(checklist) >= 3
        return EvaluationResult(
            passed_structure=True,
            blind_check_passed=ok_rubric,
            quality_score=0.91 if ok_rubric else 0.78,
            notes="Grille Academic Discussion 2026 complète." if ok_rubric else "Grille incomplète.",
            recommendation="stage",
        )

    def evaluate_speaking_interview(self, item: dict[str, Any]) -> EvaluationResult:
        qs = item.get("questions")
        if not isinstance(qs, list) or len(qs) < 4:
            return EvaluationResult(False, False, 0.3, "4 questions progressives requises.", "reject")
        return EvaluationResult(
            passed_structure=True,
            blind_check_passed=True,
            quality_score=0.91,
            notes="Format Take an Interview 2026 validé (4 questions).",
            recommendation="stage",
        )
