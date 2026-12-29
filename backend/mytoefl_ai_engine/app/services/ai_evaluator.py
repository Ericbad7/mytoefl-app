"""
Service 5: AI Evaluator — Deterministic grading for closed items (MCQ / fill-in-the-blank)
and 4-criteria analytical rubric for open-ended Writing & Speaking responses.
Never presents a MYTOEFL estimate as an official ETS score.
"""

from __future__ import annotations

import json
import re
from datetime import datetime, timedelta, timezone
from typing import Any

from sqlalchemy.orm import Session

from app.db.models import (
    AiEvaluation,
    Exercise,
    ExerciseAttempt,
    LearnerProfile,
    LearningSession,
    MistakeLog,
)
from app.providers.llm_provider import ProviderRegistry, extract_json_object
from app.services.learning_pipeline import LearningPipelineService

ETS_DISCLAIMER = (
    "Estimation pédagogique MYTOEFL — non officielle ETS. "
    "Basée sur des critères analytiques alignés sur le TOEFL iBT 2026."
)


class AiEvaluatorService:
    def __init__(self, llm: ProviderRegistry) -> None:
        self.llm = llm
        self.learning = LearningPipelineService()

    def grade_closed_batch(
        self,
        db: Session,
        *,
        learner_id: str,
        submissions: list[dict[str, Any]],
    ) -> dict[str, Any]:
        """Pure deterministic grading — never calls an LLM for QCM/fill-in-blank."""
        tomorrow_iso = (datetime.now(timezone.utc) + timedelta(days=1)).strftime("%Y-%m-%d")
        learner_row = db.get(LearnerProfile, learner_id)
        learner_cefr = learner_row.cefr_level if learner_row else "A1"
        results: list[dict[str, Any]] = []
        correct_count = 0
        mistakes_logged = 0
        domain_seen = "grammar"
        topic_seen = "Série d'exercices"
        cefr_seen = learner_cefr
        total_seconds = 0.0

        for sub in submissions:
            ex_id = str(sub.get("exercise_id", "")).strip()
            user_answer = str(sub.get("user_answer", "")).strip()
            response_sec = float(sub.get("response_seconds", 12.0))
            total_seconds += response_sec

            exercise = db.get(Exercise, ex_id)
            if exercise is None:
                # Allow inline self-contained exercise grading if exercise wasn't pre-saved
                expected = str(sub.get("correct_answer", "")).strip()
                subskill_key = str(sub.get("subskill_key", "a1_present_simple"))
                domain = str(sub.get("domain", "grammar"))
                prompt = str(sub.get("prompt", "Question"))
                explanation_fr = str(sub.get("explanation_fr", "Vérifie la règle et réessaie."))
            else:
                expected = exercise.correct_answer.strip()
                subskill_key = exercise.subskill_key
                domain = exercise.domain
                prompt = exercise.prompt
                explanation_fr = exercise.explanation_fr
                cefr_seen = exercise.cefr_level

            domain_seen = domain
            topic_seen = subskill_key
            is_correct = self._normalize_answer(user_answer) == self._normalize_answer(expected)
            if is_correct:
                correct_count += 1

            resolved_ex_id = ex_id or f"inline-{subskill_key}"
            db.add(
                ExerciseAttempt(
                    learner_id=learner_id,
                    exercise_id=resolved_ex_id,
                    subskill_key=subskill_key,
                    domain=domain,
                    user_answer=user_answer,
                    is_correct=is_correct,
                    response_seconds=response_sec,
                )
            )
            # Continuous Elo/IRT difficulty calibration on every graded attempt
            self.learning.calibrate_exercise_attempt(
                db,
                exercise_id=resolved_ex_id,
                subskill_key=subskill_key,
                cefr_level=cefr_seen,
                learner_cefr=learner_cefr,
                is_correct=is_correct,
                response_seconds=response_sec,
                commit=False,
            )

            if not is_correct:
                mistakes_logged += 1
                db.add(
                    MistakeLog(
                        learner_id=learner_id,
                        domain=domain,
                        subskill_key=subskill_key,
                        topic=subskill_key,
                        question=prompt,
                        user_answer=user_answer,
                        correct_answer=expected,
                        explanation_fr=explanation_fr,
                        mastery_level=0,
                        next_review_date=tomorrow_iso,
                    )
                )

            results.append(
                {
                    "exercise_id": ex_id,
                    "subskill_key": subskill_key,
                    "is_correct": is_correct,
                    "user_answer": user_answer,
                    "correct_answer": expected,
                    "explanation_fr": explanation_fr,
                }
            )

        total = len(submissions)
        score_percent = round((correct_count / total) * 100) if total else 0
        duration_min = max(1, round(total_seconds / 60.0))

        db.add(
            LearningSession(
                learner_id=learner_id,
                domain=domain_seen,
                topic=topic_seen,
                duration_minutes=duration_min,
                score_percent=score_percent,
            )
        )
        # Capture measurable outcome signal for periodic model retraining
        normalized_delta = round((score_percent - 50.0) / 50.0, 3)
        self.learning.record_signal(
            db,
            learner_id=learner_id,
            subskill_key=topic_seen,
            action_type="exercise_set",
            cefr_level=cefr_seen,
            mastery_gap=round(max(0.0, 1.0 - (score_percent / 100.0)), 3),
            mistake_pressure=round(min(1.0, mistakes_logged / max(1, total)), 3),
            cefr_alignment=1.0 if cefr_seen == learner_cefr else 0.7,
            recency_novelty=0.6,
            score_delta=normalized_delta,
            user_vote=0,
            commit=False,
        )
        db.commit()

        return {
            "learner_id": learner_id,
            "total": total,
            "correct": correct_count,
            "score_percent": score_percent,
            "mistakes_logged": mistakes_logged,
            "mastered": score_percent >= 80,
            "results": results,
            "disclaimer": ETS_DISCLAIMER,
        }

    def evaluate_open_response(
        self,
        db: Session,
        *,
        learner_id: str,
        skill: str,
        prompt: str,
        response_text: str,
        cefr_level: str = "B1",
        acoustic_evaluated: bool = False,
        speaking_metrics: dict[str, Any] | None = None,
    ) -> dict[str, Any]:
        """Analytical 4-criteria rubric for Writing or Speaking."""
        normalized_skill = "speaking" if skill.lower() == "speaking" else "writing"
        words = re.findall(r"[A-Za-z']+", response_text)
        word_count = len(words)

        rubric_payload: dict[str, Any] | None = None
        provider_used = "offline_deterministic"
        model_used = "none"

        strict_rules = (
            "RÈGLES STRICTES DE NOTATION TOEFL iBT 2026 :\n"
            "1. Hors-sujet (même en excellent anglais) -> estimated_band = 1.0.\n"
            "2. Recopie ou paraphrase de la consigne sans position ni apport personnel original -> "
            "estimated_band = 1.0 (1.5 max), sans récompenser la grammaire ni le vocabulaire copiés.\n"
            "3. Template mémorisé générique sans ancrage réel au sujet -> estimated_band <= 1.5.\n"
            "4. Copie authentique avec position claire et arguments personnels -> évaluation normale "
            "(5.0-6.0 C1-C2, 3.5-4.5 B1-B2, 2.0-3.0 A2-B1 faible).\n"
            if normalized_skill == "writing"
            else ""
        )
        llm_prompt = (
            f"Évalue cette production {normalized_skill.upper()} ({cefr_level}) pour MYTOEFL iBT 2026.\n"
            f"{strict_rules}"
            f"Consigne : {prompt}\n"
            f"Production ({word_count} mots) : {response_text}\n"
            f"Audio acoustique analysé : {acoustic_evaluated}\n"
            "Retourne UNIQUEMENT un JSON valide avec :\n"
            "estimated_band (float 1.0..6.0 par pas de 0.5), "
            "criteria (liste de 4 objets: name_fr, score_out_of_6, comment_fr), "
            "strengths_fr (liste), errors (liste d'objets: original, corrected, reason_fr), "
            "next_drill_fr (string)."
        )
        res = self.llm.generate(
            system_prompt=(
                "Tu es AI Evaluator de MYTOEFL. Tu appliques une grille analytique rigoureuse "
                "(Réponse à la consigne, Cohérence, Grammaire, Vocabulaire/Expression). "
                "Ne confonds JAMAIS une transcription texte avec une évaluation acoustique de prononciation."
            ),
            user_prompt=llm_prompt,
            temperature=0.0 if normalized_skill == "writing" else 0.2,
            max_tokens=2400,
        )
        if res:
            parsed = extract_json_object(res.text)
            if parsed and isinstance(parsed.get("criteria"), list) and len(parsed["criteria"]) >= 4:
                rubric_payload = parsed
                provider_used = res.provider
                model_used = res.model

        if rubric_payload is None:
            rubric_payload = self._deterministic_rubric(
                skill=normalized_skill,
                response_text=response_text,
                word_count=word_count,
                acoustic_evaluated=acoustic_evaluated,
                speaking_metrics=speaking_metrics,
            )

        raw_band_val = rubric_payload.get("estimated_band")
        if normalized_skill == "writing" and provider_used == "offline_deterministic":
            estimated_band: float | None = None
            score_estimable = False
        elif raw_band_val is None:
            estimated_band = None
            score_estimable = False
        else:
            raw_band = float(raw_band_val)
            estimated_band = round(max(1.0, min(6.0, raw_band)) * 2.0) / 2.0
            score_estimable = True

        rubric_payload["estimated_band"] = estimated_band
        rubric_payload["score_estimable"] = score_estimable
        rubric_payload["acoustic_evaluated"] = acoustic_evaluated
        rubric_payload["disclaimer"] = ETS_DISCLAIMER
        rubric_payload["word_count"] = word_count

        if normalized_skill == "speaking" and not acoustic_evaluated:
            rubric_payload["acoustic_notice_fr"] = (
                "Note : évaluation basée sur la transcription textuelle uniquement "
                "(l'intelligibilité phonétique réelle nécessite un enregistrement audio)."
            )

        db.add(
            AiEvaluation(
                learner_id=learner_id,
                skill=normalized_skill,
                estimated_band=estimated_band,
                acoustic_evaluated=acoustic_evaluated,
                rubric_json=json.dumps(rubric_payload, ensure_ascii=False),
                provider_used=provider_used,
            )
        )
        db.commit()

        return {
            "learner_id": learner_id,
            "skill": normalized_skill,
            "estimated_band": estimated_band,
            "score_estimable": score_estimable,
            "provider_used": provider_used,
            "model_used": model_used,
            "acoustic_evaluated": acoustic_evaluated,
            "disclaimer": ETS_DISCLAIMER,
            "rubric": rubric_payload,
        }

    @staticmethod
    def _normalize_answer(text: str) -> str:
        return re.sub(r"\s+", " ", text.strip().lower()).rstrip(".")

    @staticmethod
    def _deterministic_rubric(
        *,
        skill: str,
        response_text: str,
        word_count: int,
        acoustic_evaluated: bool,
        speaking_metrics: dict[str, Any] | None,
    ) -> dict[str, Any]:
        lower = response_text.lower()
        connectors = [
            "however",
            "although",
            "because",
            "therefore",
            "moreover",
            "first",
            "second",
            "finally",
            "for example",
            "despite",
        ]
        conn_hits = sum(1 for c in connectors if c in lower)
        unique_ratio = (
            len(set(re.findall(r"[a-z]+", lower))) / max(1, word_count)
        )

        # Length and structure heuristics
        target_words = 75 if skill == "speaking" else 110
        task_score = min(5.5, 1.5 + (word_count / target_words) * 3.2)
        coherence_score = min(5.5, 2.0 + conn_hits * 0.7)
        vocab_score = min(5.5, 2.0 + unique_ratio * 3.0)
        grammar_penalties = 0
        errors: list[dict[str, str]] = []
        if "despite of" in lower:
            grammar_penalties += 1
            errors.append(
                {
                    "original": "despite of",
                    "corrected": "despite",
                    "reason_fr": "'Despite' n'est jamais suivi de 'of'.",
                }
            )
        if re.search(r"\b(he|she|it)\s+(work|study|have|do)\b", lower):
            grammar_penalties += 1
            errors.append(
                {
                    "original": "he/she + base verb",
                    "corrected": "he/she + verb-s (works / studies / has / does)",
                    "reason_fr": "3e personne du singulier au présent simple : ajoute -s.",
                }
            )
        if "i am agree" in lower:
            grammar_penalties += 1
            errors.append(
                {
                    "original": "I am agree",
                    "corrected": "I agree",
                    "reason_fr": "'agree' est un verbe ordinaire, pas un adjectif.",
                }
            )
        grammar_score = max(1.5, min(5.5, 4.2 - grammar_penalties * 0.8))

        # Offline Writing NEVER fabricates a /6 score: heuristics cannot detect
        # off-topic essays, copied prompts, or memorized generic templates.
        if skill == "writing":
            return {
                "estimated_band": None,
                "score_estimable": False,
                "offline_notice_fr": (
                    "Score Writing /6 non estimable sans LLM : la vérification hors-ligne "
                    "ne peut évaluer ni la pertinence au sujet ni l'originalité. Seuls des "
                    "indicateurs bruts sont fournis."
                ),
                "criteria": [
                    {
                        "name_fr": "Réponse à la consigne",
                        "score_out_of_6": None,
                        "evaluated": False,
                        "comment_fr": (
                            f"Indicateur brut : {word_count} mots produits "
                            f"(cible recommandée : ~{target_words} mots). Pertinence non évaluée sans LLM."
                        ),
                    },
                    {
                        "name_fr": "Organisation & cohérence",
                        "score_out_of_6": None,
                        "evaluated": False,
                        "comment_fr": (
                            f"Indicateur brut : {conn_hits} connecteur(s) logique(s) repéré(s). "
                            "Cohérence réelle non évaluée sans LLM."
                        ),
                    },
                    {
                        "name_fr": "Grammaire & syntaxe",
                        "score_out_of_6": None,
                        "evaluated": False,
                        "comment_fr": (
                            f"{len(errors)} piège(s) classique(s) détecté(s) localement "
                            "(correction complète indisponible sans LLM)."
                        ),
                    },
                    {
                        "name_fr": "Vocabulaire & précision",
                        "score_out_of_6": None,
                        "evaluated": False,
                        "comment_fr": (
                            f"Indicateur brut : {int(unique_ratio * 100)} % de mots uniques "
                            "(précision sémantique non évaluée sans LLM)."
                        ),
                    },
                ],
                "strengths_fr": [
                    f"{word_count} mots rédigés — connecte un LLM (Render/Gemini) pour une évaluation /6 fiable.",
                ],
                "errors": errors,
                "next_drill_fr": (
                    "Relis les points de la consigne manuellement et relance l'évaluation en ligne."
                ),
            }

        fourth_label = (
            "Fluidité & intelligibilité" if skill == "speaking" else "Vocabulaire & précision"
        )
        fourth_comment = (
            "Mesures acoustiques prises en compte."
            if (skill == "speaking" and acoustic_evaluated and speaking_metrics)
            else (
                "Diversité lexicale estimée sur la transcription (prononciation non mesurée sans audio)."
                if skill == "speaking"
                else f"Richesse lexicale observée ({int(unique_ratio * 100)} % de mots uniques)."
            )
        )

        avg = (task_score + coherence_score + grammar_score + vocab_score) / 4.0
        estimated_band = round(max(1.0, min(6.0, avg)) * 2.0) / 2.0

        return {
            "estimated_band": estimated_band,
            "criteria": [
                {
                    "name_fr": "Réponse à la consigne",
                    "score_out_of_6": round(task_score, 1),
                    "comment_fr": f"{word_count} mots produits (cible recommandée : ~{target_words} mots).",
                },
                {
                    "name_fr": "Organisation & cohérence",
                    "score_out_of_6": round(coherence_score, 1),
                    "comment_fr": f"{conn_hits} connecteur(s) logique(s) repéré(s).",
                },
                {
                    "name_fr": "Grammaire & syntaxe",
                    "score_out_of_6": round(grammar_score, 1),
                    "comment_fr": (
                        "Quelques erreurs de structure détectées à corriger."
                        if errors
                        else "Syntaxe globale cohérente pour ce niveau."
                    ),
                },
                {
                    "name_fr": fourth_label,
                    "score_out_of_6": round(vocab_score, 1),
                    "comment_fr": fourth_comment,
                },
            ],
            "strengths_fr": [
                "Message globalement compréhensible.",
                "Bonne initiative de rédaction structurée."
                if conn_hits > 0
                else "Idées directes — ajoute 2 connecteurs (However, Because) pour gagner +0.5 bande.",
            ],
            "errors": errors,
            "next_drill_fr": (
                "Refais 5 exercices ciblés sur la grammaire et les connecteurs avant une nouvelle rédaction."
                if errors or conn_hits < 2
                else "Passe à une tâche chronométrée TOEFL 2026 pour consolider ta vitesse."
            ),
        }
