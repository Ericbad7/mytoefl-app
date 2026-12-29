"""Pydantic v2 request/response contracts for MYTOEFL AI ENGINE."""

from __future__ import annotations

from typing import Any
from pydantic import BaseModel, Field


class LearnerAnalyzeRequest(BaseModel):
    learner_id: str = Field(..., min_length=1, max_length=64)
    name: str = Field(default="Candidat TOEFL", max_length=120)
    cefr_level: str = Field(default="A1", max_length=16)
    target_band: float = Field(default=4.5, ge=1.0, le=6.0)
    daily_minutes: int = Field(default=45, ge=10, le=240)
    exam_date_iso: str = Field(default="", max_length=32)


class ChatTurnItem(BaseModel):
    role: str = Field(..., pattern="^(user|assistant)$")
    content: str = Field(..., min_length=1, max_length=2500)


class OrchestrateTurnRequest(BaseModel):
    learner_id: str = Field(..., min_length=1, max_length=64)
    message: str = Field(..., min_length=1, max_length=4000)
    name: str | None = None
    cefr_level: str | None = None
    target_band: float | None = Field(default=None, ge=1.0, le=6.0)
    requested_intent: str | None = None
    history: list[ChatTurnItem] = Field(default_factory=list, max_length=24)
    memory_notes: list[str] = Field(default_factory=list, max_length=10)


class GenerateUnitRequest(BaseModel):
    cefr_level: str = Field(default="A1")
    domain: str = Field(default="grammar")
    subskill_key: str = Field(default="a1_present_simple")
    topic_title: str = Field(default="Present Simple & Questions")


class ExerciseAnswerItem(BaseModel):
    exercise_id: str
    user_answer: str
    response_seconds: float = Field(default=12.0, ge=0.0, le=600.0)
    correct_answer: str | None = None
    subskill_key: str | None = None
    domain: str | None = None
    prompt: str | None = None
    explanation_fr: str | None = None


class SubmitExercisesRequest(BaseModel):
    learner_id: str = Field(..., min_length=1, max_length=64)
    submissions: list[ExerciseAnswerItem] = Field(..., min_length=1, max_length=30)


class EvaluateOpenRequest(BaseModel):
    learner_id: str = Field(..., min_length=1, max_length=64)
    skill: str = Field(default="writing")
    prompt: str = Field(..., min_length=1, max_length=2000)
    response_text: str = Field(..., min_length=1, max_length=6000)
    cefr_level: str = Field(default="B1")
    acoustic_evaluated: bool = False
    speaking_metrics: dict[str, Any] | None = None


class DesignExamRequest(BaseModel):
    domain: str = Field(default="reading")
    cefr_level: str = Field(default="B1")
    topic: str = Field(default="University & Science")


class AdaptPlanRequest(BaseModel):
    learner_id: str = Field(..., min_length=1, max_length=64)
    daily_minutes: int | None = Field(default=None, ge=10, le=240)
    exam_date_iso: str | None = None


class IngestResourceRequest(BaseModel):
    title: str = Field(..., min_length=2, max_length=240)
    raw_content: str = Field(..., min_length=10, max_length=20000)
    url: str = Field(default="", max_length=500)
    category: str = Field(default="english_learning")
    cefr_level: str = Field(default="B1")
    license_name: str = Field(default="CC-BY-SA-4.0")
    auto_verify: bool = False


class RecordSignalRequest(BaseModel):
    learner_id: str = Field(..., min_length=1, max_length=64)
    subskill_key: str = Field(..., min_length=1, max_length=64)
    action_type: str = Field(default="coach_explanation", max_length=32)
    cefr_level: str = Field(default="B1", max_length=16)
    mastery_gap: float = Field(default=0.5, ge=0.0, le=1.0)
    mistake_pressure: float = Field(default=0.2, ge=0.0, le=1.0)
    cefr_alignment: float = Field(default=1.0, ge=0.0, le=1.0)
    recency_novelty: float = Field(default=0.5, ge=0.0, le=1.0)
    score_delta: float = Field(default=0.0, ge=-1.0, le=1.0)
    user_vote: int = Field(default=0, ge=-1, le=1)
    prompt_text: str = Field(default="", max_length=3000)
    response_text: str = Field(default="", max_length=6000)


class TrainModelRequest(BaseModel):
    model_name: str = Field(default="adaptive_ranker", max_length=64)
    min_samples: int = Field(default=10, ge=5, le=10000)
    learning_rate: float = Field(default=0.08, gt=0.0, le=0.5)
    epochs: int = Field(default=120, ge=10, le=1000)


class LlmGenerateRequest(BaseModel):
    prompt: str = Field(..., min_length=4, max_length=12000)
    system_prompt: str = Field(
        default="Tu es MYTOEFL AI ENGINE (Pré-A1 à C1 + TOEFL iBT 2026). Suis strictement le format demandé.",
        max_length=2000,
    )
    temperature: float = Field(default=0.35, ge=0.0, le=1.2)
    max_tokens: int = Field(default=2048, ge=64, le=4096)


class TopicTransformRequest(BaseModel):
    raw_input: str = Field(..., min_length=3, max_length=15000)
    input_format: str = Field(default="auto", max_length=24)  # auto | topic | text | notes | url
    cefr_level: str = Field(default="B1", max_length=16)
    target_band: float = Field(default=4.5, ge=1.0, le=6.0)
    source_url: str = Field(default="", max_length=500)


class SpeakingAudioEvaluateRequest(BaseModel):
    prompt: str = Field(..., min_length=10, max_length=12000)
    audio_clips_b64: list[str] = Field(default_factory=list, max_length=10)
    mime_type: str = Field(default="audio/mp4", max_length=64)
    system_prompt: str = Field(
        default=(
            "Tu es un examinateur pédagogique TOEFL iBT 2026 (estimation pédagogique MYTOEFL, "
            "non officielle ETS). Écoute réellement chaque fichier audio fourni et réponds "
            "strictement dans le format JSON demandé."
        ),
        max_length=2000,
    )
    temperature: float = Field(default=0.25, ge=0.0, le=1.0)
    max_tokens: int = Field(default=1600, ge=128, le=4096)

