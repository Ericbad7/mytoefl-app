"""
MYTOEFL AI ENGINE — Central Pedagogical Orchestrator.
Implements the 8-step pedagogical pipeline:
1. Receive learner turn & context
2. Classify pedagogical intent
3. Consult LearnerIntelligence profile & mastery
4. Retrieve verified RAG context via ResearchAgent
5. Decide best pedagogical intervention
6. Dispatch to the specialized service (Teacher / Generator / Evaluator / Exam / Adaptive)
7. Validate structured card output for Flutter
8. Persist telemetry & recommend next concrete step
"""

from __future__ import annotations

from typing import Any

from sqlalchemy.orm import Session

from app.config import EngineSettings
from app.providers.llm_provider import ProviderRegistry
from app.services.adaptive_learning import AdaptiveLearningService
from app.services.ai_evaluator import AiEvaluatorService
from app.services.ai_teacher import AiTeacherService
from app.services.content_generator import ContentGeneratorService
from app.services.exam_designer import ExamDesignerService
from app.services.learner_intelligence import LearnerIntelligenceService
from app.services.learning_pipeline import LearningPipelineService
from app.services.research_agent import ResearchAgentService
from app.services.topic_to_toefl import TopicToToeflService


class PedagogicalOrchestrator:
    def __init__(self, settings: EngineSettings, llm: ProviderRegistry) -> None:
        self.settings = settings
        self.llm = llm
        self.learner = LearnerIntelligenceService()
        self.teacher = AiTeacherService(llm)
        self.generator = ContentGeneratorService(llm)
        self.exam = ExamDesignerService(llm)
        self.evaluator = AiEvaluatorService(llm)
        self.adaptive = AdaptiveLearningService()
        self.research = ResearchAgentService()
        self.learning = LearningPipelineService()
        self.studio = TopicToToeflService(llm)

    def handle_turn(
        self,
        db: Session,
        *,
        learner_id: str,
        message: str,
        cefr_level: str | None = None,
        target_band: float | None = None,
        name: str | None = None,
        requested_intent: str | None = None,
    ) -> dict[str, Any]:
        # Step 1: Ensure learner exists & sync optional profile updates from Flutter
        profile = self.learner.ensure_learner(
            db,
            learner_id,
            name=name or "Candidat TOEFL",
            cefr_level=cefr_level or "A1",
            target_band=target_band or 4.5,
        )
        if cefr_level and profile.cefr_level != cefr_level:
            profile.cefr_level = cefr_level
            db.commit()
        if target_band and profile.target_band != target_band:
            profile.target_band = target_band
            db.commit()

        # Step 2: Analyze intent
        intent = requested_intent or self._classify_intent(message)

        # Step 3: Consult LearnerIntelligence
        snapshot = self.learner.analyze(db, learner_id)

        # Step 4: Retrieve verified knowledge snippets
        rag_snippets = self.research.retrieve(db, query=message, verified_only=True, limit=3)

        # Step 5 & 6: Pedagogical decision & specialist dispatch
        weakest = snapshot.weakest_subskill
        response_type = "text"
        text_reply = ""
        card_payload: dict[str, Any] | None = None
        provider_used = "offline_deterministic"
        is_online = False
        next_suggestions: list[str] = []

        if intent == "study_plan":
            plan = self.adaptive.generate_study_plan(db, snapshot=snapshot)
            response_type = "study_plan"
            text_reply = plan["rationale_fr"]
            card_payload = {"type": "study_plan", **plan}
            next_suggestions = [
                f"Commencer la leçon : {weakest['label_fr']}",
                "Faire les 5 exercices progressifs",
            ]

        elif intent == "lesson":
            taught = self.teacher.teach(
                snapshot=snapshot,
                user_message=message,
                rag_snippets=rag_snippets,
                requested_card_type="lesson",
            )
            response_type = taught["type"]
            text_reply = taught["text"]
            card_payload = taught["card"]
            provider_used = taught["provider"]
            is_online = taught["is_online"]
            next_suggestions = [
                "Générer 5 exercices sur cette leçon",
                "Donne-moi un autre exemple simple",
            ]

        elif intent == "exercise_set":
            unit = self.generator.generate_unit(
                db,
                cefr_level=snapshot.cefr_level,
                domain=weakest["domain"],
                subskill_key=weakest["key"],
                topic_title=weakest["label_fr"],
                require_validation=self.settings.require_content_validation,
            )
            first_ex = unit["payload"]["exercises"][0]
            response_type = "exercise"
            text_reply = (
                f"J'ai préparé 5 exercices progressifs sur « {weakest['label_fr']} » "
                f"({snapshot.cefr_level}). Voici la première question :"
            )
            card_payload = {
                "type": "exercise",
                "unit_id": unit["unit_id"],
                "review_status": unit["status"],
                "badge": f"EXERCICE · {snapshot.cefr_level}",
                "level": snapshot.cefr_level,
                "question_index": 1,
                "total_questions": len(unit["payload"]["exercises"]),
                "instruction": f"Choisis la bonne réponse ({weakest['label_fr']})",
                "question": first_ex["prompt"],
                "choices": first_ex["choices"],
                "answer_index": first_ex["choices"].index(first_ex["correct_answer"]),
                "explanation_fr": first_ex["explanation_fr"],
                "exercise_ids": unit["exercise_ids"],
                "all_exercises": unit["payload"]["exercises"],
            }
            next_suggestions = ["Corriger mes réponses", "Adapter mon programme"]

        elif intent == "exam":
            exam = self.exam.design_mini_exam(
                db,
                domain=snapshot.priority_domain,
                cefr_level=snapshot.cefr_level,
            )
            p = exam["payload"]
            response_type = "exercise"
            text_reply = f"Mini-épreuve TOEFL iBT 2026 ({snapshot.priority_domain}) prête :"
            card_payload = {
                "type": "exercise",
                "exam_id": exam["exam_id"],
                "review_status": exam["status"],
                "badge": f"TOEFL 2026 · {snapshot.priority_domain.upper()}",
                "level": snapshot.cefr_level,
                "instruction": p.get("prompt_body", ""),
                "question": p["question"],
                "choices": p["choices"],
                "answer_index": (
                    p["choices"].index(p["answer"])
                    if p.get("answer") in p.get("choices", [])
                    else 0
                ),
                "explanation_fr": p.get("explanation_fr", ""),
            }
            next_suggestions = ["Voir mon profil de maîtrise", "Adapter mon programme"]

        elif intent == "evaluate_open":
            eval_res = self.evaluator.evaluate_open_response(
                db,
                learner_id=learner_id,
                skill="writing",
                prompt="Production libre soumise dans le Coach IA",
                response_text=message,
                cefr_level=snapshot.cefr_level,
                acoustic_evaluated=False,
            )
            response_type = "evaluation"
            text_reply = (
                f"Évaluation analytique MYTOEFL : {eval_res['estimated_band']}/6 "
                "(estimation pédagogique non officielle ETS)."
            )
            card_payload = {
                "type": "evaluation",
                "skill": eval_res["skill"],
                "estimated_band": eval_res["estimated_band"],
                "disclaimer": eval_res["disclaimer"],
                "rubric": eval_res["rubric"],
            }
            provider_used = eval_res["provider_used"]
            is_online = provider_used != "offline_deterministic"
            next_suggestions = ["Faire 5 exercices correctifs", "Réécrire ma réponse"]

        else:
            taught = self.teacher.teach(
                snapshot=snapshot,
                user_message=message,
                rag_snippets=rag_snippets,
                requested_card_type="text",
            )
            response_type = taught["type"]
            text_reply = taught["text"]
            card_payload = taught["card"]
            provider_used = taught["provider"]
            is_online = taught["is_online"]
            next_suggestions = [
                f"Faire une leçon sur {weakest['label_fr']}",
                "Générer 5 exercices progressifs",
                "Voir mon programme adapté",
            ]

        return {
            "intent": intent,
            "type": response_type,
            "text": text_reply,
            "card": card_payload,
            "provider": provider_used,
            "is_online": is_online,
            "learner_diagnosis_fr": snapshot.diagnosis_fr,
            "priority_domain": snapshot.priority_domain,
            "cefr_level": snapshot.cefr_level,
            "sources": [
                {"title": r["title"], "url": r["url"], "license": r["license_name"]}
                for r in rag_snippets
            ],
            "next_suggestions": next_suggestions,
        }

    @staticmethod
    def _classify_intent(message: str) -> str:
        m = message.lower().strip()
        if any(k in m for k in ("programme", "plan", "planning", "study plan", "quoi faire")):
            return "study_plan"
        if any(k in m for k in ("exercice", "quiz", "entrainer", "entraîner", "practice", "qcm")):
            return "exercise_set"
        if any(k in m for k in ("leçon", "lecon", "cours", "lesson", "apprendre", "explique la règle")):
            return "lesson"
        if any(k in m for k in ("simulation", "examen", "mini-test", "toefl test", "épreuve")):
            return "exam"
        if any(k in m for k in ("corrige", "correct my", "évalue", "evalue", "dear professor")):
            return "evaluate_open"
        return "explain"
