"""
MYTOEFL AI ENGINE — SQLAlchemy 2.0 Data Model (12 Core Pedagogical Entities).
Supports SQLite out-of-the-box for zero-setup dev and PostgreSQL (+ pgvector) in production.
"""

from __future__ import annotations

from datetime import datetime, timezone
from sqlalchemy import (
    Boolean,
    Column,
    DateTime,
    Float,
    Integer,
    String,
    Text,
    create_engine,
    text,
)
from sqlalchemy.orm import DeclarativeBase, Session, sessionmaker


def utcnow() -> datetime:
    return datetime.now(timezone.utc)


class Base(DeclarativeBase):
    pass


class LearnerProfile(Base):
    __tablename__ = "learner_profiles"

    learner_id = Column(String(64), primary_key=True)
    name = Column(String(120), nullable=False, default="Candidat TOEFL")
    cefr_level = Column(String(16), nullable=False, default="A1")
    target_band = Column(Float, nullable=False, default=4.5)
    daily_minutes = Column(Integer, nullable=False, default=45)
    exam_date_iso = Column(String(32), nullable=False, default="")
    reading_band = Column(Float, nullable=False, default=1.5)
    listening_band = Column(Float, nullable=False, default=1.5)
    writing_band = Column(Float, nullable=False, default=1.5)
    speaking_band = Column(Float, nullable=False, default=1.5)
    streak_days = Column(Integer, nullable=False, default=0)
    updated_at = Column(DateTime, default=utcnow, onupdate=utcnow)


class SkillMastery(Base):
    __tablename__ = "skill_mastery"

    id = Column(Integer, primary_key=True, autoincrement=True)
    learner_id = Column(String(64), nullable=False, index=True)
    subskill_key = Column(String(64), nullable=False, index=True)
    domain = Column(String(32), nullable=False)
    label_fr = Column(String(160), nullable=False)
    cefr_level = Column(String(16), nullable=False, default="A1")
    mastery_pct = Column(Float, nullable=False, default=40.0)
    attempts = Column(Integer, nullable=False, default=0)
    correct_count = Column(Integer, nullable=False, default=0)
    avg_seconds = Column(Float, nullable=False, default=0.0)
    confidence = Column(Float, nullable=False, default=0.25)
    updated_at = Column(DateTime, default=utcnow, onupdate=utcnow)


class LearningObjective(Base):
    __tablename__ = "learning_objectives"

    id = Column(Integer, primary_key=True, autoincrement=True)
    learner_id = Column(String(64), nullable=False, index=True)
    subskill_key = Column(String(64), nullable=False)
    title_fr = Column(String(200), nullable=False)
    prerequisite_key = Column(String(64), nullable=False, default="")
    status = Column(String(24), nullable=False, default="active")  # active | mastered
    priority = Column(Integer, nullable=False, default=1)
    created_at = Column(DateTime, default=utcnow)


class Lesson(Base):
    __tablename__ = "lessons"

    id = Column(String(80), primary_key=True)
    cefr_level = Column(String(16), nullable=False, index=True)
    domain = Column(String(32), nullable=False)
    subskill_key = Column(String(64), nullable=False, index=True)
    title = Column(String(200), nullable=False)
    payload_json = Column(Text, nullable=False)
    status = Column(String(24), nullable=False, default="pending_review")  # pending_review | approved | rejected
    created_at = Column(DateTime, default=utcnow)


class Exercise(Base):
    __tablename__ = "exercises"

    id = Column(String(80), primary_key=True)
    lesson_id = Column(String(80), nullable=False, default="", index=True)
    cefr_level = Column(String(16), nullable=False)
    domain = Column(String(32), nullable=False)
    subskill_key = Column(String(64), nullable=False, index=True)
    exercise_type = Column(String(32), nullable=False, default="mcq")
    prompt = Column(Text, nullable=False)
    choices_json = Column(Text, nullable=False, default="[]")
    correct_answer = Column(Text, nullable=False)
    explanation_fr = Column(Text, nullable=False, default="")
    status = Column(String(24), nullable=False, default="approved")
    created_at = Column(DateTime, default=utcnow)


class ExerciseAttempt(Base):
    __tablename__ = "exercise_attempts"

    id = Column(Integer, primary_key=True, autoincrement=True)
    learner_id = Column(String(64), nullable=False, index=True)
    exercise_id = Column(String(80), nullable=False, index=True)
    subskill_key = Column(String(64), nullable=False)
    domain = Column(String(32), nullable=False)
    user_answer = Column(Text, nullable=False)
    is_correct = Column(Boolean, nullable=False, default=False)
    response_seconds = Column(Float, nullable=False, default=0.0)
    created_at = Column(DateTime, default=utcnow)


class MistakeLog(Base):
    __tablename__ = "mistake_log"

    id = Column(Integer, primary_key=True, autoincrement=True)
    learner_id = Column(String(64), nullable=False, index=True)
    domain = Column(String(32), nullable=False)
    subskill_key = Column(String(64), nullable=False, index=True)
    topic = Column(String(160), nullable=False)
    question = Column(Text, nullable=False)
    user_answer = Column(Text, nullable=False)
    correct_answer = Column(Text, nullable=False)
    explanation_fr = Column(Text, nullable=False)
    mastery_level = Column(Integer, nullable=False, default=0)
    next_review_date = Column(String(16), nullable=False, default="")
    created_at = Column(DateTime, default=utcnow)


class LearningSession(Base):
    __tablename__ = "learning_sessions"

    id = Column(Integer, primary_key=True, autoincrement=True)
    learner_id = Column(String(64), nullable=False, index=True)
    domain = Column(String(32), nullable=False)
    topic = Column(String(200), nullable=False)
    duration_minutes = Column(Integer, nullable=False, default=10)
    score_percent = Column(Integer, nullable=False, default=0)
    created_at = Column(DateTime, default=utcnow)


class StudyPlan(Base):
    __tablename__ = "study_plans"

    id = Column(Integer, primary_key=True, autoincrement=True)
    learner_id = Column(String(64), nullable=False, index=True)
    plan_date = Column(String(16), nullable=False, index=True)
    phase_code = Column(String(32), nullable=False, default="foundations")
    items_json = Column(Text, nullable=False)
    rationale_fr = Column(Text, nullable=False, default="")
    created_at = Column(DateTime, default=utcnow)


class AiEvaluation(Base):
    __tablename__ = "ai_evaluations"

    id = Column(Integer, primary_key=True, autoincrement=True)
    learner_id = Column(String(64), nullable=False, index=True)
    skill = Column(String(32), nullable=False)
    estimated_band = Column(Float, nullable=True)
    acoustic_evaluated = Column(Boolean, nullable=False, default=False)
    rubric_json = Column(Text, nullable=False)
    provider_used = Column(String(64), nullable=False, default="offline")
    created_at = Column(DateTime, default=utcnow)


class KnowledgeResource(Base):
    __tablename__ = "knowledge_resources"

    id = Column(String(80), primary_key=True)
    title = Column(String(240), nullable=False)
    url = Column(String(500), nullable=False, default="")
    category = Column(String(32), nullable=False, index=True)
    cefr_level = Column(String(16), nullable=False, default="B1")
    license_name = Column(String(64), nullable=False, default="CC-BY-SA-4.0")
    content_clean = Column(Text, nullable=False)
    keywords = Column(Text, nullable=False, default="")
    verified = Column(Boolean, nullable=False, default=False)
    collected_at = Column(DateTime, default=utcnow)


class ContentQualityReview(Base):
    __tablename__ = "content_quality_reviews"

    id = Column(String(80), primary_key=True)
    content_type = Column(String(32), nullable=False)  # lesson | exercise | exam | resource
    cefr_level = Column(String(16), nullable=False)
    domain = Column(String(32), nullable=False)
    title = Column(String(220), nullable=False)
    payload_json = Column(Text, nullable=False)
    generator_provider = Column(String(64), nullable=False, default="offline")
    verifier_provider = Column(String(64), nullable=False, default="deterministic")
    quality_score = Column(Float, nullable=False, default=0.8)
    blind_check_passed = Column(Boolean, nullable=False, default=False)
    notes = Column(Text, nullable=False, default="")
    status = Column(String(24), nullable=False, default="pending_review")
    created_at = Column(DateTime, default=utcnow)
    reviewed_at = Column(DateTime, nullable=True)


class ExerciseCalibration(Base):
    """Learned Elo/IRT difficulty & quality anomaly telemetry per exercise."""

    __tablename__ = "exercise_calibrations"

    exercise_id = Column(String(80), primary_key=True)
    subskill_key = Column(String(64), nullable=False, index=True)
    cefr_level = Column(String(16), nullable=False, default="B1")
    elo_rating = Column(Float, nullable=False, default=1200.0)
    attempts_count = Column(Integer, nullable=False, default=0)
    correct_count = Column(Integer, nullable=False, default=0)
    avg_seconds = Column(Float, nullable=False, default=0.0)
    anomaly_flag = Column(String(32), nullable=False, default="ok")  # ok | too_easy | too_hard_or_ambiguous
    updated_at = Column(DateTime, default=utcnow, onupdate=utcnow)


class LearningSignal(Base):
    """Gold pedagogical signals (state -> action -> measurable outcome + vote) for ML & SFT."""

    __tablename__ = "learning_signals"

    id = Column(Integer, primary_key=True, autoincrement=True)
    learner_id = Column(String(64), nullable=False, index=True)
    subskill_key = Column(String(64), nullable=False, index=True)
    action_type = Column(String(32), nullable=False, default="exercise_set")
    cefr_level = Column(String(16), nullable=False, default="A1")
    mastery_gap = Column(Float, nullable=False, default=0.5)
    mistake_pressure = Column(Float, nullable=False, default=0.0)
    cefr_alignment = Column(Float, nullable=False, default=1.0)
    recency_novelty = Column(Float, nullable=False, default=0.5)
    score_delta = Column(Float, nullable=False, default=0.0)  # normalized gain [-1.0 .. +1.0]
    user_vote = Column(Integer, nullable=False, default=0)  # -1 | 0 | +1
    prompt_text = Column(Text, nullable=False, default="")
    response_text = Column(Text, nullable=False, default="")
    verified_for_sft = Column(Boolean, nullable=False, default=False)
    created_at = Column(DateTime, default=utcnow)


class ModelVersion(Base):
    """Versioned ML model registry enforcing holdout-MSE improvement before promotion."""

    __tablename__ = "model_versions"

    id = Column(Integer, primary_key=True, autoincrement=True)
    model_name = Column(String(64), nullable=False, index=True, default="adaptive_ranker")
    version_num = Column(Integer, nullable=False, default=1)
    weights_json = Column(Text, nullable=False)
    train_samples = Column(Integer, nullable=False, default=0)
    val_samples = Column(Integer, nullable=False, default=0)
    val_mse = Column(Float, nullable=False, default=1.0)
    baseline_mse = Column(Float, nullable=False, default=1.0)
    promoted = Column(Boolean, nullable=False, default=False)
    notes = Column(Text, nullable=False, default="")
    created_at = Column(DateTime, default=utcnow)


def _migrate_ai_evaluations_nullable_band(engine: Any) -> None:
    """Idempotent startup migration ensuring `ai_evaluations.estimated_band` allows NULL
    on already-deployed PostgreSQL and SQLite databases created before this change."""
    dialect = engine.dialect.name
    with engine.begin() as conn:
        if dialect == "postgresql":
            row = conn.execute(
                text(
                    "SELECT is_nullable FROM information_schema.columns "
                    "WHERE table_name = 'ai_evaluations' AND column_name = 'estimated_band'"
                )
            ).fetchone()
            if row and str(row[0]).upper() == "NO":
                conn.execute(
                    text("ALTER TABLE ai_evaluations ALTER COLUMN estimated_band DROP NOT NULL")
                )
        elif dialect == "sqlite":
            cols = conn.execute(text("PRAGMA table_info(ai_evaluations)")).fetchall()
            band_col = next((c for c in cols if c[1] == "estimated_band"), None)
            # PRAGMA table_info row: (cid, name, type, notnull, dflt_value, pk)
            if band_col is not None and int(band_col[3]) == 1:
                conn.execute(
                    text(
                        """
                        CREATE TABLE ai_evaluations_new (
                            id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
                            learner_id VARCHAR(64) NOT NULL,
                            skill VARCHAR(32) NOT NULL,
                            estimated_band FLOAT,
                            acoustic_evaluated BOOLEAN NOT NULL DEFAULT 0,
                            rubric_json TEXT NOT NULL,
                            provider_used VARCHAR(64) NOT NULL DEFAULT 'offline',
                            created_at DATETIME
                        )
                        """
                    )
                )
                conn.execute(
                    text(
                        """
                        INSERT INTO ai_evaluations_new
                            (id, learner_id, skill, estimated_band, acoustic_evaluated, rubric_json, provider_used, created_at)
                        SELECT
                            id, learner_id, skill, estimated_band, acoustic_evaluated, rubric_json, provider_used, created_at
                        FROM ai_evaluations
                        """
                    )
                )
                conn.execute(text("DROP TABLE ai_evaluations"))
                conn.execute(text("ALTER TABLE ai_evaluations_new RENAME TO ai_evaluations"))
                conn.execute(
                    text(
                        "CREATE INDEX IF NOT EXISTS ix_ai_evaluations_learner_id "
                        "ON ai_evaluations (learner_id)"
                    )
                )


def create_session_factory(database_url: str) -> sessionmaker[Session]:
    # Normalize Render/Railway `postgres://` URLs for SQLAlchemy 2.0
    normalized_url = database_url.strip()
    if normalized_url.startswith("postgres://"):
        normalized_url = "postgresql+psycopg2://" + normalized_url[len("postgres://") :]
    elif normalized_url.startswith("postgresql://"):
        normalized_url = "postgresql+psycopg2://" + normalized_url[len("postgresql://") :]

    connect_args = {"check_same_thread": False} if normalized_url.startswith("sqlite") else {}
    engine = create_engine(normalized_url, connect_args=connect_args, future=True)
    Base.metadata.create_all(bind=engine)
    _migrate_ai_evaluations_nullable_band(engine)
    return sessionmaker(bind=engine, autoflush=False, autocommit=False, expire_on_commit=False)
