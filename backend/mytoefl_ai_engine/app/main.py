"""
MYTOEFL AI ENGINE — FastAPI Application Entrypoint.
Provides secure Bearer-token auth (when configured), sliding-window RPM rate limiting,
and REST endpoints for all 7 specialized pedagogical services + central orchestrator.
"""

from __future__ import annotations

import base64
import time
from collections import defaultdict, deque
from typing import Any, Generator

from fastapi import Depends, FastAPI, Header, HTTPException, Request, status
from fastapi.middleware.cors import CORSMiddleware
from sqlalchemy.orm import Session

from app.config import EngineSettings, get_settings
from app.db.models import (
    AiEvaluation,
    ContentQualityReview,
    ExerciseAttempt,
    LearnerProfile,
    LearningObjective,
    LearningSession,
    LearningSignal,
    MistakeLog,
    SkillMastery,
    StudyPlan,
    create_session_factory,
)
from app.providers.llm_provider import ProviderRegistry
from app.schemas.api_models import (
    AdaptPlanRequest,
    DesignExamRequest,
    EvaluateOpenRequest,
    GenerateUnitRequest,
    IngestResourceRequest,
    LearnerAnalyzeRequest,
    LlmGenerateRequest,
    OrchestrateTurnRequest,
    RecordSignalRequest,
    SpeakingAudioEvaluateRequest,
    SubmitExercisesRequest,
    TopicTransformRequest,
    TrainModelRequest,
)
from app.services.orchestrator import PedagogicalOrchestrator


def create_app(
    settings: EngineSettings | None = None,
    llm_registry: ProviderRegistry | None = None,
) -> FastAPI:
    cfg = settings or get_settings()
    registry = llm_registry or ProviderRegistry.from_env()
    session_factory = create_session_factory(cfg.database_url)
    orchestrator = PedagogicalOrchestrator(cfg, registry)

    app = FastAPI(
        title=cfg.app_name,
        version=cfg.app_version,
        description=(
            "Moteur central de décision pédagogique MYTOEFL : Learner Intelligence, "
            "AI Teacher, Content Generator, Exam Designer, AI Evaluator, Adaptive Learning "
            "et Research Agent."
        ),
    )

    app.add_middleware(
        CORSMiddleware,
        allow_origins=["*"],
        allow_credentials=False,
        allow_methods=["GET", "POST", "DELETE", "OPTIONS"],
        allow_headers=["Authorization", "Content-Type"],
    )

    # Lightweight per-client sliding-window RPM limiter
    rate_buckets: dict[str, deque[float]] = defaultdict(deque)

    def get_db() -> Generator[Session, None, None]:
        db = session_factory()
        try:
            yield db
        finally:
            db.close()

    def verify_auth_and_rate(
        request: Request,
        authorization: str | None = Header(default=None),
    ) -> None:
        if cfg.api_token:
            expected = f"Bearer {cfg.api_token}"
            if authorization != expected:
                raise HTTPException(
                    status_code=status.HTTP_401_UNAUTHORIZED,
                    detail="Jeton Bearer invalide ou manquant.",
                )
        client_key = request.client.host if request.client else "local"
        now = time.monotonic()
        bucket = rate_buckets[client_key]
        while bucket and now - bucket[0] > 60.0:
            bucket.popleft()
        if len(bucket) >= cfg.rate_limit_per_minute:
            raise HTTPException(
                status_code=status.HTTP_429_TOO_MANY_REQUESTS,
                detail="Limite de requêtes par minute atteinte. Réessaie dans quelques secondes.",
            )
        bucket.append(now)

    @app.get("/v1/health")
    def health() -> dict[str, Any]:
        return {
            "status": "ok",
            "engine": cfg.app_name,
            "version": cfg.app_version,
            "active_llm_providers": registry.active_provider_names(),
            "mode": "hybrid_online" if registry.active_provider_names() else "offline_deterministic",
            "validation_gate_enabled": cfg.require_content_validation,
        }

    @app.post("/v1/learner/analyze", dependencies=[Depends(verify_auth_and_rate)])
    def analyze_learner(
        body: LearnerAnalyzeRequest,
        db: Session = Depends(get_db),
    ) -> dict[str, Any]:
        orchestrator.learner.ensure_learner(
            db,
            body.learner_id,
            name=body.name,
            cefr_level=body.cefr_level,
            target_band=body.target_band,
            daily_minutes=body.daily_minutes,
            exam_date_iso=body.exam_date_iso,
        )
        snap = orchestrator.learner.analyze(db, body.learner_id)
        return {
            "learner_id": snap.learner_id,
            "name": snap.name,
            "cefr_level": snap.cefr_level,
            "target_band": snap.target_band,
            "overall_band": snap.overall_band,
            "domain_mastery": snap.domain_mastery,
            "priority_domain": snap.priority_domain,
            "weakest_subskill": snap.weakest_subskill,
            "active_mistakes_count": snap.active_mistakes_count,
            "diagnosis_fr": snap.diagnosis_fr,
            "subskills": snap.subskills,
        }

    @app.post("/v1/orchestrate/turn", dependencies=[Depends(verify_auth_and_rate)])
    def orchestrate_turn(
        body: OrchestrateTurnRequest,
        db: Session = Depends(get_db),
    ) -> dict[str, Any]:
        return orchestrator.handle_turn(
            db,
            learner_id=body.learner_id,
            message=body.message,
            cefr_level=body.cefr_level,
            target_band=body.target_band,
            name=body.name,
            requested_intent=body.requested_intent,
            history=[t.model_dump() for t in body.history],
            memory_notes=body.memory_notes,
        )

    @app.delete("/v1/learner/{learner_id}", dependencies=[Depends(verify_auth_and_rate)])
    def delete_learner_data(
        learner_id: str,
        db: Session = Depends(get_db),
    ) -> dict[str, Any]:
        """Right-to-erasure endpoint: purges all stored data & telemetry for a learner."""
        deleted = 0
        for model in (
            LearningSignal,
            AiEvaluation,
            StudyPlan,
            LearningSession,
            MistakeLog,
            ExerciseAttempt,
            LearningObjective,
            SkillMastery,
            LearnerProfile,
        ):
            deleted += (
                db.query(model)
                .filter(model.learner_id == learner_id)
                .delete(synchronize_session=False)
            )
        db.commit()
        return {"learner_id": learner_id, "deleted_rows": deleted, "status": "deleted"}

    @app.post("/v1/content/generate-unit", dependencies=[Depends(verify_auth_and_rate)])
    def generate_unit(
        body: GenerateUnitRequest,
        db: Session = Depends(get_db),
    ) -> dict[str, Any]:
        return orchestrator.generator.generate_unit(
            db,
            cefr_level=body.cefr_level,
            domain=body.domain,
            subskill_key=body.subskill_key,
            topic_title=body.topic_title,
            require_validation=cfg.require_content_validation,
        )

    @app.get("/v1/content/reviews", dependencies=[Depends(verify_auth_and_rate)])
    def list_reviews(
        status_filter: str = "pending_review",
        db: Session = Depends(get_db),
    ) -> dict[str, Any]:
        rows = (
            db.query(ContentQualityReview)
            .filter_by(status=status_filter)
            .order_by(ContentQualityReview.created_at.desc())
            .limit(50)
            .all()
        )
        return {
            "count": len(rows),
            "items": [
                {
                    "id": r.id,
                    "content_type": r.content_type,
                    "cefr_level": r.cefr_level,
                    "domain": r.domain,
                    "title": r.title,
                    "quality_score": r.quality_score,
                    "blind_check_passed": r.blind_check_passed,
                    "status": r.status,
                    "notes": r.notes,
                }
                for r in rows
            ],
        }

    @app.post("/v1/content/reviews/{review_id}/approve", dependencies=[Depends(verify_auth_and_rate)])
    def approve_review(
        review_id: str,
        db: Session = Depends(get_db),
    ) -> dict[str, Any]:
        ok = orchestrator.generator.approve_review(db, review_id)
        if not ok:
            raise HTTPException(status_code=404, detail="Contenu introuvable dans la file de validation.")
        return {"review_id": review_id, "status": "approved"}

    @app.post("/v1/exercises/submit", dependencies=[Depends(verify_auth_and_rate)])
    def submit_exercises(
        body: SubmitExercisesRequest,
        db: Session = Depends(get_db),
    ) -> dict[str, Any]:
        return orchestrator.evaluator.grade_closed_batch(
            db,
            learner_id=body.learner_id,
            submissions=[item.model_dump() for item in body.submissions],
        )

    @app.post("/v1/evaluate/open", dependencies=[Depends(verify_auth_and_rate)])
    def evaluate_open(
        body: EvaluateOpenRequest,
        db: Session = Depends(get_db),
    ) -> dict[str, Any]:
        return orchestrator.evaluator.evaluate_open_response(
            db,
            learner_id=body.learner_id,
            skill=body.skill,
            prompt=body.prompt,
            response_text=body.response_text,
            cefr_level=body.cefr_level,
            acoustic_evaluated=body.acoustic_evaluated,
            speaking_metrics=body.speaking_metrics,
        )

    @app.post("/v1/exam/design", dependencies=[Depends(verify_auth_and_rate)])
    def design_exam(
        body: DesignExamRequest,
        db: Session = Depends(get_db),
    ) -> dict[str, Any]:
        return orchestrator.exam.design_mini_exam(
            db,
            domain=body.domain,
            cefr_level=body.cefr_level,
            topic=body.topic,
        )

    @app.post("/v1/plan/adapt", dependencies=[Depends(verify_auth_and_rate)])
    def adapt_plan(
        body: AdaptPlanRequest,
        db: Session = Depends(get_db),
    ) -> dict[str, Any]:
        snap = orchestrator.learner.analyze(db, body.learner_id)
        return orchestrator.adaptive.generate_study_plan(
            db,
            snapshot=snap,
            daily_minutes=body.daily_minutes,
            exam_date_iso=body.exam_date_iso,
        )

    @app.post("/v1/research/ingest", dependencies=[Depends(verify_auth_and_rate)])
    def ingest_research(
        body: IngestResourceRequest,
        db: Session = Depends(get_db),
    ) -> dict[str, Any]:
        return orchestrator.research.ingest_resource(
            db,
            title=body.title,
            raw_content=body.raw_content,
            url=body.url,
            category=body.category,
            cefr_level=body.cefr_level,
            license_name=body.license_name,
            auto_verify=body.auto_verify,
        )

    # ── Continuous ML Learning Pipeline Endpoints ────────────────────────────

    @app.post("/v1/ml/signals", dependencies=[Depends(verify_auth_and_rate)])
    def record_ml_signal(
        body: RecordSignalRequest,
        db: Session = Depends(get_db),
    ) -> dict[str, Any]:
        return orchestrator.learning.record_signal(
            db,
            learner_id=body.learner_id,
            subskill_key=body.subskill_key,
            action_type=body.action_type,
            cefr_level=body.cefr_level,
            mastery_gap=body.mastery_gap,
            mistake_pressure=body.mistake_pressure,
            cefr_alignment=body.cefr_alignment,
            recency_novelty=body.recency_novelty,
            score_delta=body.score_delta,
            user_vote=body.user_vote,
            prompt_text=body.prompt_text,
            response_text=body.response_text,
        )

    @app.get("/v1/ml/calibrations", dependencies=[Depends(verify_auth_and_rate)])
    def list_ml_calibrations(
        anomalies_only: bool = False,
        db: Session = Depends(get_db),
    ) -> dict[str, Any]:
        items = orchestrator.learning.list_calibrations(
            db,
            anomalies_only=anomalies_only,
        )
        return {"count": len(items), "items": items}

    @app.post("/v1/ml/train", dependencies=[Depends(verify_auth_and_rate)])
    def train_ml_model(
        body: TrainModelRequest,
        db: Session = Depends(get_db),
    ) -> dict[str, Any]:
        return orchestrator.learning.train_ranker_model(
            db,
            model_name=body.model_name,
            min_samples=body.min_samples,
            learning_rate=body.learning_rate,
            epochs=body.epochs,
        )

    @app.get("/v1/ml/models", dependencies=[Depends(verify_auth_and_rate)])
    def list_ml_models(
        model_name: str = "adaptive_ranker",
        db: Session = Depends(get_db),
    ) -> dict[str, Any]:
        weights, active_ver = orchestrator.learning.get_active_weights(db, model_name)
        history = orchestrator.learning.list_model_versions(db, model_name=model_name)
        return {
            "model_name": model_name,
            "active_version": active_ver,
            "active_weights": weights,
            "history": history,
        }

    @app.get("/v1/ml/export-dataset", dependencies=[Depends(verify_auth_and_rate)])
    def export_sft_dataset(
        limit: int = 2000,
        db: Session = Depends(get_db),
    ) -> dict[str, Any]:
        return orchestrator.learning.export_validated_jsonl(db, limit=limit)

    @app.post("/v1/llm/generate", dependencies=[Depends(verify_auth_and_rate)])
    def llm_generate(body: LlmGenerateRequest) -> dict[str, Any]:
        res = orchestrator.llm.generate(
            system_prompt=body.system_prompt,
            user_prompt=body.prompt,
            temperature=body.temperature,
            max_tokens=body.max_tokens,
        )
        if res is None:
            return {
                "text": "",
                "provider": "offline",
                "model": "none",
                "is_online": False,
            }
        return {
            "text": res.text,
            "provider": res.provider,
            "model": res.model,
            "is_online": res.is_online,
        }

    @app.post("/v1/studio/transform", dependencies=[Depends(verify_auth_and_rate)])
    def studio_transform_topic(body: TopicTransformRequest) -> dict[str, Any]:
        return orchestrator.studio.transform(
            raw_input=body.raw_input,
            input_format=body.input_format,
            cefr_level=body.cefr_level,
            target_band=body.target_band,
            source_url=body.source_url,
        )

    @app.post("/v1/evaluate/speaking-audio", dependencies=[Depends(verify_auth_and_rate)])
    def evaluate_speaking_audio(body: SpeakingAudioEvaluateRequest) -> dict[str, Any]:
        max_clips = 4
        max_clip_bytes = 2 * 1024 * 1024  # 2 Mo par clip
        clips = [c.strip() for c in body.audio_clips_b64 if c and c.strip()]
        if len(clips) > max_clips:
            raise HTTPException(
                status_code=status.HTTP_413_REQUEST_ENTITY_TOO_LARGE,
                detail=f"Maximum {max_clips} clips audio autorisés par entretien.",
            )
        for idx, b64 in enumerate(clips):
            try:
                raw = base64.b64decode(b64, validate=True)
            except Exception as exc:
                raise HTTPException(
                    status_code=status.HTTP_400_BAD_REQUEST,
                    detail=f"Clip audio #{idx + 1} invalide (base64 corrompu).",
                ) from exc
            if len(raw) > max_clip_bytes:
                raise HTTPException(
                    status_code=status.HTTP_413_REQUEST_ENTITY_TOO_LARGE,
                    detail=f"Le clip audio #{idx + 1} dépasse la limite de 2 Mo.",
                )

        if not clips:
            res = orchestrator.llm.generate(
                system_prompt=body.system_prompt,
                user_prompt=body.prompt,
                temperature=body.temperature,
                max_tokens=body.max_tokens,
            )
            if res is None:
                return {
                    "text": "",
                    "provider": "offline",
                    "model": "none",
                    "is_online": False,
                    "acoustic_evaluated": False,
                }
            return {
                "text": res.text,
                "provider": res.provider,
                "model": res.model,
                "is_online": res.is_online,
                "acoustic_evaluated": False,
            }

        res = orchestrator.llm.generate_multimodal(
            system_prompt=body.system_prompt,
            user_prompt=body.prompt,
            audio_clips_b64=clips,
            mime_type=body.mime_type,
            temperature=body.temperature,
            max_tokens=body.max_tokens,
        )
        if res is None:
            return {
                "text": "",
                "provider": "offline",
                "model": "none",
                "is_online": False,
                "acoustic_evaluated": False,
            }
        return {
            "text": res.text,
            "provider": res.provider,
            "model": res.model,
            "is_online": res.is_online,
            "acoustic_evaluated": True,
        }

    return app


app = create_app()
