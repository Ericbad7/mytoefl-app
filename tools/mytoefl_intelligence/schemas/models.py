from __future__ import annotations

from typing import Any, Literal
from pydantic import BaseModel, Field


CefrLevel = Literal["A2", "B1", "B2", "C1", "C2"]
DomainName = Literal["reading", "listening", "writing", "speaking", "grammar", "vocabulary"]
ReviewStatus = Literal["pending_review", "approved", "rejected"]


class SubskillMastery(BaseModel):
    subskill_key: str
    domain: DomainName
    label_fr: str
    cefr_level: str = "B1"
    mastery_pct: float = Field(ge=0.0, le=100.0)
    attempts: int = 0
    active_mistakes: int = 0
    confidence: float = Field(default=0.25, ge=0.0, le=1.0)


class DomainSummary(BaseModel):
    domain: DomainName
    label_fr: str
    mastery_pct: float
    status_fr: str
    weakest_subskill: str
    subskills: list[SubskillMastery]


class PedagogicalRecommendation(BaseModel):
    priority: int = Field(ge=1, le=3)
    domain: DomainName
    subskill_key: str
    title_fr: str
    reason_fr: str
    recommended_action: str


class MasteryProfileReport(BaseModel):
    learner_name: str
    estimated_cefr: str
    estimated_band_6: float
    target_band_6: float
    overall_mastery_pct: float
    disclaimer: str = "Estimation pédagogique d'entraînement (distincte des scores officiels ETS)."
    domains: list[DomainSummary]
    recommendations: list[PedagogicalRecommendation]
    nightly_generation_targets: list[dict[str, str]]


class ReviewQueueItem(BaseModel):
    id: str
    item_type: Literal["course", "reading", "listening", "writing", "speaking", "resource"]
    domain: DomainName
    cefr_level: str
    title: str
    payload: dict[str, Any]
    evaluator_score: float = Field(default=0.0, ge=0.0, le=1.0)
    blind_check_passed: bool = False
    evaluator_notes: str = ""
    status: ReviewStatus = "pending_review"
    created_at: str
    reviewed_at: str = ""
