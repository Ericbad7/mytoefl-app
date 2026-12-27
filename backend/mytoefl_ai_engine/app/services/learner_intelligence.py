"""Service 1: Learner Intelligence — 30-subskill Pré-A1→C1 mastery & diagnostics."""

from __future__ import annotations

from dataclasses import dataclass
from typing import Any

from sqlalchemy.orm import Session

from app.db.models import (
    ExerciseAttempt,
    LearnerProfile,
    LearningObjective,
    MistakeLog,
    SkillMastery,
)
from app.services.learning_pipeline import LearningPipelineService

# Curriculum catalog with explicit prerequisites (Pré-A1 -> A1 -> A2 -> B1 -> B2 -> C1)
CURRICULUM_CATALOG: list[dict[str, str]] = [
    {"key": "pre_a1_phonetics", "domain": "listening", "cefr": "Pré-A1", "prereq": "", "label_fr": "Sons anglais, TH/H & paires minimales"},
    {"key": "pre_a1_be_have", "domain": "grammar", "cefr": "Pré-A1", "prereq": "", "label_fr": "Verbes BE / HAVE & phrases simples"},
    {"key": "a1_present_simple", "domain": "grammar", "cefr": "A1", "prereq": "pre_a1_be_have", "label_fr": "Present Simple, Do/Does & routines"},
    {"key": "a1_daily_vocab", "domain": "vocabulary", "cefr": "A1", "prereq": "", "label_fr": "Vocabulaire quotidien, articles & horaires"},
    {"key": "a1_basic_reading", "domain": "reading", "cefr": "A1", "prereq": "a1_daily_vocab", "label_fr": "Compréhension de phrases & messages courts"},
    {"key": "a1_basic_speaking", "domain": "speaking", "cefr": "A1", "prereq": "pre_a1_phonetics", "label_fr": "Se présenter & demandes polies (Can/Would like)"},
    {"key": "a2_past_simple", "domain": "grammar", "cefr": "A2", "prereq": "a1_present_simple", "label_fr": "Past Simple (réguliers & irréguliers)"},
    {"key": "a2_future_comparatives", "domain": "grammar", "cefr": "A2", "prereq": "a2_past_simple", "label_fr": "Futur (Going to/Will) & Comparatifs"},
    {"key": "a2_short_paragraphs", "domain": "writing", "cefr": "A2", "prereq": "a2_past_simple", "label_fr": "Construire un paragraphe clair (because/so/but)"},
    {"key": "a2_daily_dialogues", "domain": "listening", "cefr": "A2", "prereq": "pre_a1_phonetics", "label_fr": "Dialogues quotidiens & annonces simples"},
    {"key": "b1_present_perfect", "domain": "grammar", "cefr": "B1", "prereq": "a2_past_simple", "label_fr": "Present Perfect vs Past Simple (since/for)"},
    {"key": "b1_build_a_sentence", "domain": "writing", "cefr": "B1", "prereq": "a2_short_paragraphs", "label_fr": "Build a Sentence (ordre SVOPT)"},
    {"key": "b1_daily_life_reading", "domain": "reading", "cefr": "B1", "prereq": "a1_basic_reading", "label_fr": "Read in Daily Life (TOEFL 2026)"},
    {"key": "b1_listen_choose_response", "domain": "listening", "cefr": "B1", "prereq": "a2_daily_dialogues", "label_fr": "Listen & Choose a Response"},
    {"key": "b1_listen_and_repeat", "domain": "speaking", "cefr": "B1", "prereq": "a1_basic_speaking", "label_fr": "Listen and Repeat (fidélité & rythme)"},
    {"key": "b2_coherence_connectors", "domain": "writing", "cefr": "B2", "prereq": "b1_present_perfect", "label_fr": "Connecteurs logiques (Despite/Although/However)"},
    {"key": "b2_write_an_email", "domain": "writing", "cefr": "B2", "prereq": "b2_coherence_connectors", "label_fr": "Write an Email (registre & complétude)"},
    {"key": "b2_complete_the_words", "domain": "reading", "cefr": "B2", "prereq": "b1_daily_life_reading", "label_fr": "Complete the Words (C-Test)"},
    {"key": "b2_academic_vocab", "domain": "vocabulary", "cefr": "B2", "prereq": "a1_daily_vocab", "label_fr": "Vocabulaire académique & faux amis"},
    {"key": "b2_interview_fluency", "domain": "speaking", "cefr": "B2", "prereq": "b1_listen_and_repeat", "label_fr": "Take an Interview (fluidité 45s)"},
    {"key": "c1_inversions", "domain": "grammar", "cefr": "C1", "prereq": "b2_coherence_connectors", "label_fr": "Inversions négatives & conditionnels C1"},
    {"key": "c1_academic_discussion", "domain": "writing", "cefr": "C1", "prereq": "b2_write_an_email", "label_fr": "Write for an Academic Discussion"},
    {"key": "c1_inference_rhetoric", "domain": "reading", "cefr": "C1", "prereq": "b2_complete_the_words", "label_fr": "Inférences & fonction rhétorique C1"},
    {"key": "c1_academic_talk", "domain": "listening", "cefr": "C1", "prereq": "b1_listen_choose_response", "label_fr": "Academic Talk & prise de notes C1"},
]

CEFR_ORDER = {"Pré-A1": 0, "A1": 1, "A2": 2, "B1": 3, "B2": 4, "C1": 5}


@dataclass
class LearnerSnapshot:
    learner_id: str
    name: str
    cefr_level: str
    target_band: float
    overall_band: float
    domain_mastery: dict[str, float]
    priority_domain: str
    weakest_subskill: dict[str, Any]
    active_mistakes_count: int
    diagnosis_fr: str
    subskills: list[dict[str, Any]]


class LearnerIntelligenceService:
    """Deterministic statistical mastery engine (never uses an LLM for math)."""

    def ensure_learner(
        self,
        db: Session,
        learner_id: str,
        *,
        name: str = "Candidat TOEFL",
        cefr_level: str = "A1",
        target_band: float = 4.5,
        daily_minutes: int = 45,
        exam_date_iso: str = "",
    ) -> LearnerProfile:
        profile = db.get(LearnerProfile, learner_id)
        if profile is None:
            base = {"Pré-A1": 1.0, "A1": 1.5, "A2": 2.0, "B1": 3.0, "B2": 4.0, "C1": 5.0}.get(cefr_level, 1.5)
            profile = LearnerProfile(
                learner_id=learner_id,
                name=name,
                cefr_level=cefr_level,
                target_band=target_band,
                daily_minutes=daily_minutes,
                exam_date_iso=exam_date_iso,
                reading_band=base,
                listening_band=base,
                writing_band=max(1.0, base - 0.5),
                speaking_band=max(1.0, base - 0.5),
            )
            db.add(profile)
            db.commit()
            db.refresh(profile)
        return profile

    def analyze(self, db: Session, learner_id: str) -> LearnerSnapshot:
        profile = self.ensure_learner(db, learner_id)
        attempts = db.query(ExerciseAttempt).filter_by(learner_id=learner_id).all()
        mistakes = (
            db.query(MistakeLog)
            .filter(MistakeLog.learner_id == learner_id, MistakeLog.mastery_level < 3)
            .all()
        )

        # Group real attempts & unresolved mistakes per subskill
        attempts_by_key: dict[str, list[ExerciseAttempt]] = {}
        for a in attempts:
            attempts_by_key.setdefault(a.subskill_key, []).append(a)
        mistakes_by_key: dict[str, int] = {}
        for m in mistakes:
            mistakes_by_key[m.subskill_key] = mistakes_by_key.get(m.subskill_key, 0) + 1

        user_rank = CEFR_ORDER.get(profile.cefr_level, 1)
        band_by_domain = {
            "reading": profile.reading_band,
            "listening": profile.listening_band,
            "writing": profile.writing_band,
            "speaking": profile.speaking_band,
            "grammar": (profile.writing_band + profile.reading_band) / 2.0,
            "vocabulary": (profile.reading_band + profile.listening_band) / 2.0,
        }

        existing_rows = {
            r.subskill_key: r
            for r in db.query(SkillMastery).filter_by(learner_id=learner_id).all()
        }

        subskill_dicts: list[dict[str, Any]] = []
        domain_buckets: dict[str, list[float]] = {
            d: [] for d in ["reading", "listening", "writing", "speaking", "grammar", "vocabulary"]
        }

        for spec in CURRICULUM_CATALOG:
            key = spec["key"]
            domain = spec["domain"]
            s_rank = CEFR_ORDER.get(spec["cefr"], 1)
            band = band_by_domain.get(domain, 2.0)
            baseline = max(12.0, min(95.0, ((band - 1.0) / 5.0) * 80.0 + 15.0))
            diff = s_rank - user_rank
            if diff >= 2:
                baseline -= 18.0
            elif diff == 1:
                baseline -= 8.0
            elif diff <= -1:
                baseline += 8.0

            att_list = attempts_by_key.get(key, [])
            err_cnt = mistakes_by_key.get(key, 0)
            correct_cnt = sum(1 for a in att_list if a.is_correct)
            avg_sec = (
                round(sum(a.response_seconds for a in att_list) / len(att_list), 1)
                if att_list
                else 0.0
            )

            if att_list:
                # Blend prior baseline with real Bayesian Knowledge Tracing posterior
                bkt_p = LearningPipelineService.bkt_posterior(
                    [bool(a.is_correct) for a in att_list],
                    p_init=max(0.15, min(0.85, baseline / 100.0)),
                )
                computed = baseline * 0.25 + (bkt_p * 100.0) * 0.75
            else:
                computed = baseline
            computed = round(max(8.0, min(98.0, computed - err_cnt * 7.5)), 1)
            confidence = round(min(0.98, 0.25 + len(att_list) * 0.12), 2)

            row = existing_rows.get(key)
            if row is None:
                row = SkillMastery(
                    learner_id=learner_id,
                    subskill_key=key,
                    domain=domain,
                    label_fr=spec["label_fr"],
                    cefr_level=spec["cefr"],
                )
                db.add(row)
            row.mastery_pct = computed
            row.attempts = len(att_list)
            row.correct_count = correct_cnt
            row.avg_seconds = avg_sec
            row.confidence = confidence

            # Only weight subskills at or just above learner's CEFR into domain summary
            if s_rank <= user_rank + 1:
                domain_buckets[domain].append(computed)

            subskill_dicts.append(
                {
                    "key": key,
                    "domain": domain,
                    "cefr": spec["cefr"],
                    "prereq": spec["prereq"],
                    "label_fr": spec["label_fr"],
                    "mastery_pct": computed,
                    "attempts": len(att_list),
                    "avg_seconds": avg_sec,
                    "active_mistakes": err_cnt,
                }
            )

        db.commit()

        domain_mastery = {
            d: round(sum(vals) / len(vals), 1) if vals else 40.0
            for d, vals in domain_buckets.items()
        }
        priority_domain = min(domain_mastery, key=lambda d: domain_mastery[d])

        # Select weakest level-appropriate subskill (checking prerequisite first!)
        eligible = [s for s in subskill_dicts if CEFR_ORDER.get(s["cefr"], 1) <= user_rank + 1]
        eligible.sort(key=lambda s: (s["mastery_pct"], -s["active_mistakes"]))
        weakest = eligible[0] if eligible else subskill_dicts[0]

        # Prerequisite guard: if prereq exists and is < 65%, teach prereq FIRST!
        if weakest["prereq"]:
            prereq_item = next((s for s in subskill_dicts if s["key"] == weakest["prereq"]), None)
            if prereq_item and prereq_item["mastery_pct"] < 65.0:
                weakest = prereq_item

        # Persist active learning objective
        existing_obj = (
            db.query(LearningObjective)
            .filter_by(learner_id=learner_id, subskill_key=weakest["key"], status="active")
            .first()
        )
        if existing_obj is None:
            db.add(
                LearningObjective(
                    learner_id=learner_id,
                    subskill_key=weakest["key"],
                    title_fr=weakest["label_fr"],
                    prerequisite_key=weakest["prereq"],
                    priority=1,
                )
            )
            db.commit()

        overall = round(
            (
                profile.reading_band
                + profile.listening_band
                + profile.writing_band
                + profile.speaking_band
            )
            / 4.0
            * 2.0
        ) / 2.0

        diagnosis_fr = (
            f"Priorité actuelle ({profile.cefr_level}) : renforcer « {weakest['label_fr']} » "
            f"({weakest['mastery_pct']:.0f} % en {weakest['domain']}). "
            f"Maîtrise cette notion avant d'augmenter la difficulté vers le palier suivant."
        )

        return LearnerSnapshot(
            learner_id=learner_id,
            name=profile.name,
            cefr_level=profile.cefr_level,
            target_band=profile.target_band,
            overall_band=overall,
            domain_mastery=domain_mastery,
            priority_domain=priority_domain,
            weakest_subskill=weakest,
            active_mistakes_count=len(mistakes),
            diagnosis_fr=diagnosis_fr,
            subskills=subskill_dicts,
        )
