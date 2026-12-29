"""
Service 3: Content Generator — Builds complete pedagogical units (lesson + 5 progressive
exercises + quiz + mastery criteria) and ALWAYS stages them in `content_quality_reviews`
for validation before production publication.
"""

from __future__ import annotations

import json
import time
from typing import Any

from sqlalchemy.orm import Session

from app.db.models import ContentQualityReview, Exercise, Lesson, utcnow
from app.providers.llm_provider import ProviderRegistry, extract_json_object
from app.services.item_quality_gate import check_mcq, shuffle_mcq_choices


class ContentGeneratorService:
    def __init__(self, llm: ProviderRegistry) -> None:
        self.llm = llm

    def generate_unit(
        self,
        db: Session,
        *,
        cefr_level: str,
        domain: str,
        subskill_key: str,
        topic_title: str,
        require_validation: bool = True,
    ) -> dict[str, Any]:
        unit_id = f"unit-{subskill_key}-{int(time.time() * 1000)}"
        generator_provider = "offline_deterministic"

        payload: dict[str, Any] | None = None
        prompt = (
            f"Conçois une unité pédagogique complète MYTOEFL ({cefr_level} · {domain}) sur : {topic_title}.\n"
            "Retourne UNIQUEMENT un JSON valide avec exactement : "
            "title, objectives (list), prerequisites (list), rule_fr, examples_en (list), toefl_trap, "
            "mastery_criteria_fr, et exercises (exactement 5 exercices QCM progressifs avec prompt, choices[4], correct_answer, explanation_fr)."
        )
        res = self.llm.generate(
            system_prompt="Tu es Content Generator de MYTOEFL AI ENGINE (Pré-A1 à C1 + TOEFL 2026).",
            user_prompt=prompt,
            temperature=0.35,
            max_tokens=2200,
        )
        if res:
            parsed = extract_json_object(res.text)
            if parsed and self._validate_unit_structure(parsed)[0]:
                payload = parsed
                generator_provider = res.provider

        if payload is None:
            payload = self._deterministic_unit(cefr_level, domain, subskill_key, topic_title)

        ok, reason = self._validate_unit_structure(payload)
        if not ok:
            raise ValueError(f"Unité rejetée au contrôle structurel : {reason}")

        # Independent verification: try a DIFFERENT provider if available.
        # Honest governance: never claim blind_check_passed=True without an independent verifier.
        verifier_provider = "psychometric_gate_only"
        blind_passed = False
        quality_score = 0.86 if generator_provider != "offline_deterministic" else 0.82
        notes = "Contrôle structurel et psychométrique OK — relecture humaine requise."

        if generator_provider != "offline_deterministic":
            verify_res = self.llm.generate(
                system_prompt="You are an independent TOEFL curriculum verifier. Reply ONLY JSON {\"ok\": true, \"score\": 0.92, \"notes\": \"...\"}.",
                user_prompt=f"Verify pedagogical clarity and unambiguous answer keys:\n{json.dumps(payload['exercises'], ensure_ascii=False)}",
                temperature=0.0,
                max_tokens=300,
                exclude_provider=generator_provider,
            )
            if verify_res:
                verifier_provider = verify_res.provider
                vjson = extract_json_object(verify_res.text)
                if vjson:
                    blind_passed = bool(vjson.get("ok", True))
                    quality_score = float(vjson.get("score", 0.9))
                    notes = str(vjson.get("notes", notes))

        payload["exercises"] = [
            shuffle_mcq_choices(ex) for ex in payload["exercises"]
        ]
        status = "pending_review" if require_validation else "approved"
        review = ContentQualityReview(
            id=unit_id,
            content_type="lesson",
            cefr_level=cefr_level,
            domain=domain,
            title=payload["title"],
            payload_json=json.dumps(payload, ensure_ascii=False),
            generator_provider=generator_provider,
            verifier_provider=verifier_provider,
            quality_score=quality_score,
            blind_check_passed=blind_passed,
            notes=notes,
            status=status,
        )
        db.add(review)

        # Also store lesson & its 5 exercises (status mirrors review gate!)
        lesson = Lesson(
            id=unit_id,
            cefr_level=cefr_level,
            domain=domain,
            subskill_key=subskill_key,
            title=payload["title"],
            payload_json=json.dumps(payload, ensure_ascii=False),
            status=status,
        )
        db.add(lesson)

        exercise_ids: list[str] = []
        for i, ex in enumerate(payload["exercises"]):
            ex_id = f"{unit_id}-ex{i + 1}"
            exercise_ids.append(ex_id)
            db.add(
                Exercise(
                    id=ex_id,
                    lesson_id=unit_id,
                    cefr_level=cefr_level,
                    domain=domain,
                    subskill_key=subskill_key,
                    exercise_type="mcq",
                    prompt=ex["prompt"],
                    choices_json=json.dumps(ex["choices"], ensure_ascii=False),
                    correct_answer=ex["correct_answer"],
                    explanation_fr=ex["explanation_fr"],
                    status=status,
                )
            )
        db.commit()

        return {
            "unit_id": unit_id,
            "title": payload["title"],
            "cefr_level": cefr_level,
            "domain": domain,
            "subskill_key": subskill_key,
            "status": status,
            "quality_score": quality_score,
            "blind_check_passed": blind_passed,
            "exercise_ids": exercise_ids,
            "payload": payload,
        }

    def approve_review(self, db: Session, review_id: str) -> bool:
        review = db.get(ContentQualityReview, review_id)
        if review is None:
            return False
        review.status = "approved"
        review.reviewed_at = utcnow()
        lesson = db.get(Lesson, review_id)
        if lesson is not None:
            lesson.status = "approved"
        db.query(Exercise).filter_by(lesson_id=review_id).update({"status": "approved"})
        db.commit()
        return True

    @staticmethod
    def _validate_unit_structure(payload: dict[str, Any]) -> tuple[bool, str]:
        if not str(payload.get("title", "")).strip():
            return False, "Missing title"
        exercises = payload.get("exercises")
        if not isinstance(exercises, list) or len(exercises) < 5:
            return False, "At least 5 progressive exercises required"
        for idx, ex in enumerate(exercises):
            choices = ex.get("choices")
            ans = str(ex.get("correct_answer", "")).strip()
            verdict = check_mcq(
                question=str(ex.get("prompt", "")),
                choices=choices if isinstance(choices, list) else [],
                answer=ans,
            )
            if not verdict.passed:
                return False, f"Exercise {idx + 1}: {verdict.summary_fr}"
        return True, "OK"

    @staticmethod
    def _deterministic_unit(
        cefr_level: str,
        domain: str,
        subskill_key: str,
        topic_title: str,
    ) -> dict[str, Any]:
        if cefr_level in ("Pré-A1", "A1"):
            return {
                "title": f"{cefr_level} · {topic_title}",
                "objectives": [
                    "Construire des phrases affirmatives et négatives simples",
                    "Poser une question quotidienne avec Do / Does ou BE",
                ],
                "prerequisites": ["Alphabet & pronoms personnels (I, you, he, she, we, they)"],
                "rule_fr": (
                    "Au présent simple, on ajoute '-s' avec He/She/It (she works, he studies). "
                    "Pour nier ou poser une question avec un verbe ordinaire, on utilise Do/Does + base verbale."
                ),
                "examples_en": [
                    "I study English every morning. (J'étudie l'anglais chaque matin.)",
                    "She works near the university. (Elle travaille près de l'université.)",
                    "Does he speak French? (Parle-t-il français ?)",
                ],
                "toefl_trap": "Ne dis jamais 'Does she speaks' : 'does' porte déjà le -s → 'Does she speak?'.",
                "mastery_criteria_fr": "Réussir au moins 4 exercices sur 5 (80 %).",
                "exercises": [
                    {
                        "prompt": "My name _____ Camille and I live in Lyon.",
                        "choices": ["am", "is", "are", "be"],
                        "correct_answer": "is",
                        "explanation_fr": "'My name' = 3e personne du singulier → 'is'.",
                    },
                    {
                        "prompt": "She _____ English for thirty minutes every evening.",
                        "choices": ["study", "studied", "studies", "studying"],
                        "correct_answer": "studies",
                        "explanation_fr": "Avec 'She' et une habitude ('every evening'), consonne + y → '-ies' ('studies').",
                    },
                    {
                        "prompt": "_____ you understand this simple question?",
                        "choices": ["Do", "Does", "Are", "Is"],
                        "correct_answer": "Do",
                        "explanation_fr": "Question au présent avec 'you' et un verbe ordinaire → 'Do'.",
                    },
                    {
                        "prompt": "He _____ drink coffee at night.",
                        "choices": ["don't", "doesn't", "isn't", "not"],
                        "correct_answer": "doesn't",
                        "explanation_fr": "Négation au présent simple avec 'He' → 'doesn't' + base verbale.",
                    },
                    {
                        "prompt": "Choose the correct sentence:",
                        "choices": [
                            "Does she works here?",
                            "Does she work here?",
                            "Do she work here?",
                            "Is she work here?",
                        ],
                        "correct_answer": "Does she work here?",
                        "explanation_fr": "'Does' + sujet + base verbale sans -s.",
                    },
                ],
            }

        return {
            "title": f"{cefr_level} · {topic_title}",
            "objectives": [
                "Maîtriser les structures clés attendues au TOEFL iBT 2026",
                "Éviter les calques francophones dans les phrases complexes",
            ],
            "prerequisites": ["Bases A2 (temps simples & paragraphes courts)"],
            "rule_fr": (
                "Utilise 'for' devant une durée, 'since' devant un point de départ, "
                "'despite' devant un nom/V-ing et 'although' devant Sujet + Verbe."
            ),
            "examples_en": [
                "I have studied English for two years. (J'étudie l'anglais depuis deux ans.)",
                "Despite the tight deadline, the team succeeded. (Malgré le délai serré...)",
            ],
            "toefl_trap": "Jamais 'despite of' ni 'since 3 years'.",
            "mastery_criteria_fr": "Réussir au moins 4 exercices sur 5 (80 %).",
            "exercises": [
                {
                    "prompt": "I have been preparing for the TOEFL _____ four months.",
                    "choices": ["since", "for", "during", "from"],
                    "correct_answer": "for",
                    "explanation_fr": "Devant une durée ('four months'), on utilise 'for'.",
                },
                {
                    "prompt": "_____ the heavy rain, the campus tour continued.",
                    "choices": ["Although", "Despite", "Whereas", "However"],
                    "correct_answer": "Despite",
                    "explanation_fr": "'the heavy rain' est un groupe nominal → 'Despite'.",
                },
                {
                    "prompt": "_____ the seminar was long, every student stayed attentive.",
                    "choices": ["Despite", "Although", "In spite of", "Because of"],
                    "correct_answer": "Although",
                    "explanation_fr": "'the seminar was long' est Sujet + Verbe → 'Although'.",
                },
                {
                    "prompt": "The advisor offered us much useful _____ before the presentation.",
                    "choices": ["suggestions", "advice", "comments", "examples"],
                    "correct_answer": "advice",
                    "explanation_fr": "Après 'much', il faut un nom indénombrable singulier → 'advice' (jamais de -s).",
                },
                {
                    "prompt": "Not only _____ costs, but solar power also cuts emissions.",
                    "choices": ["it lowers", "does it lower", "lowers it", "is it lower"],
                    "correct_answer": "does it lower",
                    "explanation_fr": "Inversion C1 après 'Not only' : auxiliaire + sujet + base verbale.",
                },
            ],
        }
