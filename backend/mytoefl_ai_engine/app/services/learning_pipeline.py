"""
MYTOEFL AI ENGINE — Continuous Learning Pipeline (Palier 1 & 2).

Implements 4 real, anti-regression learning mechanisms:
1. Bayesian Knowledge Tracing (BKT): updates true subskill mastery probability from sequences.
2. Elo / IRT Exercise Calibration: learns each exercise's true empirical difficulty & flags
   anomalous items (`too_easy` or `too_hard_or_ambiguous`) automatically.
3. Versioned Holdout-Validated Model Training (`ModelVersion`): trains recommendation weights
   on real `LearningSignal` outcomes and promotes ONLY if holdout MSE strictly improves.
4. Verified SFT / DPO JSONL Exporter: prepares clean training pairs strictly from human-voted
   positive outcomes (never unverified self-generated loops).
"""

from __future__ import annotations

import json
import math
from typing import Any

from sqlalchemy.orm import Session

from app.db.models import ExerciseCalibration, LearningSignal, ModelVersion

CEFR_BASE_ELO: dict[str, float] = {
    "Pré-A1": 800.0,
    "A1": 950.0,
    "A2": 1100.0,
    "B1": 1250.0,
    "B2": 1400.0,
    "C1": 1550.0,
}

DEFAULT_RANKER_WEIGHTS: dict[str, float] = {
    "bias": 0.05,
    "mastery_gap": 0.40,
    "mistake_pressure": 0.30,
    "cefr_alignment": 0.20,
    "recency_novelty": 0.10,
}


class LearningPipelineService:
    """Real statistical & ML learning loop with strict holdout promotion gates."""

    # ── 1. Bayesian Knowledge Tracing (BKT) ───────────────────────────────────

    @staticmethod
    def bkt_posterior(
        observations: list[bool],
        *,
        p_init: float = 0.35,
        p_learn: float = 0.22,
        p_guess: float = 0.25,
        p_slip: float = 0.10,
    ) -> float:
        """
        Computes posterior mastery probability P(L_t | obs_1..t) in [0.05, 0.98].
        Accounts for lucky guesses (p_guess) and careless slips (p_slip).
        """
        p_l = max(0.05, min(0.95, p_init))
        for is_correct in observations:
            if is_correct:
                num = p_l * (1.0 - p_slip)
                den = num + (1.0 - p_l) * p_guess
            else:
                num = p_l * p_slip
                den = num + (1.0 - p_l) * (1.0 - p_guess)
            p_obs = num / den if den > 1e-9 else p_l
            # Learning transition after practice opportunity
            p_l = p_obs + (1.0 - p_obs) * p_learn
            p_l = max(0.05, min(0.98, p_l))
        return round(p_l, 4)

    # ── 2. Elo / IRT Empirical Exercise Calibration ───────────────────────────

    def calibrate_exercise_attempt(
        self,
        db: Session,
        *,
        exercise_id: str,
        subskill_key: str,
        cefr_level: str,
        learner_cefr: str,
        is_correct: bool,
        response_seconds: float = 12.0,
        commit: bool = True,
    ) -> dict[str, Any]:
        """Updates an exercise's empirical Elo difficulty and checks quality anomaly flags."""
        cal = db.get(ExerciseCalibration, exercise_id)
        if cal is None:
            cal = ExerciseCalibration(
                exercise_id=exercise_id,
                subskill_key=subskill_key,
                cefr_level=cefr_level,
                elo_rating=CEFR_BASE_ELO.get(cefr_level, 1200.0),
                attempts_count=0,
                correct_count=0,
                avg_seconds=0.0,
                anomaly_flag="ok",
            )
            db.add(cal)

        learner_elo = CEFR_BASE_ELO.get(learner_cefr, 1100.0)
        # Expected probability that the learner answers correctly (logistic IRT / Elo)
        expected_p = 1.0 / (1.0 + math.pow(10.0, (cal.elo_rating - learner_elo) / 400.0))
        actual = 1.0 if is_correct else 0.0

        # Adaptive K-factor decays smoothly as sample size grows
        k_factor = max(8.0, 32.0 / math.sqrt(1.0 + cal.attempts_count / 10.0))
        # If learner fails (actual=0 < expected_p), exercise Elo goes UP (harder!)
        cal.elo_rating = round(
            max(600.0, min(2000.0, cal.elo_rating + k_factor * (expected_p - actual))),
            1,
        )

        prev_n = cal.attempts_count
        cal.attempts_count = prev_n + 1
        cal.correct_count = cal.correct_count + (1 if is_correct else 0)
        cal.avg_seconds = round(
            ((cal.avg_seconds * prev_n) + max(0.5, response_seconds)) / cal.attempts_count,
            1,
        )

        # Anomaly detection once statistically meaningful (>= 5 attempts)
        pass_rate = cal.correct_count / cal.attempts_count
        if cal.attempts_count >= 5:
            if pass_rate < 0.15:
                cal.anomaly_flag = "too_hard_or_ambiguous"
            elif pass_rate > 0.96:
                cal.anomaly_flag = "too_easy"
            else:
                cal.anomaly_flag = "ok"

        if commit:
            db.commit()

        return {
            "exercise_id": cal.exercise_id,
            "elo_rating": cal.elo_rating,
            "attempts_count": cal.attempts_count,
            "pass_rate": round(pass_rate, 3),
            "anomaly_flag": cal.anomaly_flag,
        }

    def list_calibrations(
        self,
        db: Session,
        *,
        anomalies_only: bool = False,
        limit: int = 100,
    ) -> list[dict[str, Any]]:
        q = db.query(ExerciseCalibration)
        if anomalies_only:
            q = q.filter(ExerciseCalibration.anomaly_flag != "ok")
        rows = q.order_by(ExerciseCalibration.attempts_count.desc()).limit(limit).all()
        return [
            {
                "exercise_id": r.exercise_id,
                "subskill_key": r.subskill_key,
                "cefr_level": r.cefr_level,
                "elo_rating": r.elo_rating,
                "attempts_count": r.attempts_count,
                "pass_rate": round(r.correct_count / max(1, r.attempts_count), 3),
                "avg_seconds": r.avg_seconds,
                "anomaly_flag": r.anomaly_flag,
            }
            for r in rows
        ]

    # ── 3. Gold Signal Capture ────────────────────────────────────────────────

    def record_signal(
        self,
        db: Session,
        *,
        learner_id: str,
        subskill_key: str,
        action_type: str,
        cefr_level: str,
        mastery_gap: float,
        mistake_pressure: float,
        cefr_alignment: float,
        recency_novelty: float,
        score_delta: float,
        user_vote: int = 0,
        prompt_text: str = "",
        response_text: str = "",
        commit: bool = True,
    ) -> dict[str, Any]:
        # Strict anti-collapse rule: only positive human-voted + non-negative outcome counts for SFT
        verified_for_sft = bool(
            user_vote >= 1
            and score_delta >= 0.0
            and len(prompt_text.strip()) >= 8
            and len(response_text.strip()) >= 16
        )
        row = LearningSignal(
            learner_id=learner_id,
            subskill_key=subskill_key,
            action_type=action_type,
            cefr_level=cefr_level,
            mastery_gap=max(0.0, min(1.0, mastery_gap)),
            mistake_pressure=max(0.0, min(1.0, mistake_pressure)),
            cefr_alignment=max(0.0, min(1.0, cefr_alignment)),
            recency_novelty=max(0.0, min(1.0, recency_novelty)),
            score_delta=max(-1.0, min(1.0, score_delta)),
            user_vote=max(-1, min(1, user_vote)),
            prompt_text=prompt_text.strip(),
            response_text=response_text.strip(),
            verified_for_sft=verified_for_sft,
        )
        db.add(row)
        if commit:
            db.commit()
            db.refresh(row)
        return {
            "signal_id": row.id,
            "verified_for_sft": row.verified_for_sft,
            "score_delta": row.score_delta,
        }

    # ── 4. Safe Versioned Training with Unseen Holdout Gate ──────────────────

    def get_active_weights(
        self,
        db: Session,
        model_name: str = "adaptive_ranker",
    ) -> tuple[dict[str, float], int]:
        latest = (
            db.query(ModelVersion)
            .filter_by(model_name=model_name, promoted=True)
            .order_by(ModelVersion.version_num.desc())
            .first()
        )
        if latest is None:
            return dict(DEFAULT_RANKER_WEIGHTS), 0
        try:
            parsed = json.loads(latest.weights_json)
            if isinstance(parsed, dict):
                return {k: float(v) for k, v in parsed.items()}, latest.version_num
        except Exception:
            pass
        return dict(DEFAULT_RANKER_WEIGHTS), 0

    def train_ranker_model(
        self,
        db: Session,
        *,
        model_name: str = "adaptive_ranker",
        min_samples: int = 10,
        learning_rate: float = 0.08,
        epochs: int = 120,
    ) -> dict[str, Any]:
        """
        Trains ridge-regularized linear ranker weights on historical LearningSignals.
        Evaluates on the chronological last 20% unseen holdout split and ONLY promotes
        the candidate version if `val_mse < baseline_mse`.
        """
        signals = (
            db.query(LearningSignal)
            .order_by(LearningSignal.id.asc())
            .all()
        )
        if len(signals) < min_samples:
            return {
                "status": "insufficient_data",
                "available_samples": len(signals),
                "required_samples": min_samples,
                "promoted": False,
                "message": (
                    f"Pas encore assez de signaux réels ({len(signals)}/{min_samples}) "
                    "pour entraîner une nouvelle version sans sur-apprentissage."
                ),
            }

        # Chronological 80/20 split (holdout is strictly future/unseen data)
        val_count = max(2, int(round(len(signals) * 0.2)))
        train_rows = signals[:-val_count]
        val_rows = signals[-val_count:]

        baseline_weights, active_ver = self.get_active_weights(db, model_name)
        baseline_mse = self._mse(val_rows, baseline_weights)

        # Fit candidate weights with L2 regularization (ridge) via batch gradient descent
        cand = dict(baseline_weights)
        l2 = 0.01
        n_train = float(len(train_rows))

        for _ in range(epochs):
            grads = {k: 0.0 for k in DEFAULT_RANKER_WEIGHTS}
            for s in train_rows:
                pred = self._predict(s, cand)
                err = pred - s.score_delta
                grads["bias"] += 2.0 * err / n_train
                grads["mastery_gap"] += 2.0 * err * s.mastery_gap / n_train
                grads["mistake_pressure"] += 2.0 * err * s.mistake_pressure / n_train
                grads["cefr_alignment"] += 2.0 * err * s.cefr_alignment / n_train
                grads["recency_novelty"] += 2.0 * err * s.recency_novelty / n_train

            for k in cand:
                reg = 0.0 if k == "bias" else 2.0 * l2 * cand[k]
                cand[k] = round(max(-1.5, min(1.5, cand[k] - learning_rate * (grads[k] + reg))), 5)

        val_mse = self._mse(val_rows, cand)
        # Strict anti-regression gate: candidate MUST measurably beat active baseline on unseen holdout
        promoted = val_mse < (baseline_mse - 1e-4)

        last_any = (
            db.query(ModelVersion)
            .filter_by(model_name=model_name)
            .order_by(ModelVersion.version_num.desc())
            .first()
        )
        next_ver = (last_any.version_num + 1) if last_any else 1

        notes = (
            f"Promu v{next_ver} : MSE holdout réduit de {baseline_mse:.5f} à {val_mse:.5f} "
            f"(sur {len(val_rows)} exemples jamais vus)."
            if promoted
            else f"Rejeté v{next_ver} : MSE holdout ({val_mse:.5f}) ne bat pas la version active "
            f"v{active_ver} ({baseline_mse:.5f}). Version précédente conservée."
        )

        record = ModelVersion(
            model_name=model_name,
            version_num=next_ver,
            weights_json=json.dumps(cand),
            train_samples=len(train_rows),
            val_samples=len(val_rows),
            val_mse=round(val_mse, 6),
            baseline_mse=round(baseline_mse, 6),
            promoted=promoted,
            notes=notes,
        )
        db.add(record)
        db.commit()
        db.refresh(record)

        return {
            "status": "promoted" if promoted else "rejected_no_improvement",
            "model_name": model_name,
            "version_num": next_ver,
            "promoted": promoted,
            "train_samples": len(train_rows),
            "val_samples": len(val_rows),
            "baseline_mse": round(baseline_mse, 6),
            "val_mse": round(val_mse, 6),
            "weights": cand,
            "notes": notes,
        }

    def list_model_versions(
        self,
        db: Session,
        model_name: str = "adaptive_ranker",
        limit: int = 20,
    ) -> list[dict[str, Any]]:
        rows = (
            db.query(ModelVersion)
            .filter_by(model_name=model_name)
            .order_by(ModelVersion.version_num.desc())
            .limit(limit)
            .all()
        )
        return [
            {
                "version_num": r.version_num,
                "promoted": r.promoted,
                "train_samples": r.train_samples,
                "val_samples": r.val_samples,
                "val_mse": r.val_mse,
                "baseline_mse": r.baseline_mse,
                "weights": json.loads(r.weights_json),
                "notes": r.notes,
            }
            for r in rows
        ]

    # ── 5. Verified SFT / DPO JSONL Exporter ─────────────────────────────────

    def export_validated_jsonl(
        self,
        db: Session,
        *,
        limit: int = 2000,
    ) -> dict[str, Any]:
        """
        Exports strictly verified high-signal examples (`verified_for_sft=True`)
        into standard chat-completion JSONL format ready for future LLM fine-tuning.
        """
        rows = (
            db.query(LearningSignal)
            .filter(LearningSignal.verified_for_sft.is_(True))
            .order_by(LearningSignal.created_at.desc())
            .limit(limit)
            .all()
        )
        lines: list[str] = []
        for r in rows:
            sample = {
                "messages": [
                    {
                        "role": "system",
                        "content": (
                            f"You are MYTOEFL AI Teacher ({r.cefr_level} · {r.subskill_key}). "
                            "Explain clearly in French with accurate English examples."
                        ),
                    },
                    {"role": "user", "content": r.prompt_text},
                    {"role": "assistant", "content": r.response_text},
                ],
                "metadata": {
                    "subskill_key": r.subskill_key,
                    "cefr_level": r.cefr_level,
                    "score_delta": r.score_delta,
                    "user_vote": r.user_vote,
                },
            }
            lines.append(json.dumps(sample, ensure_ascii=False))

        return {
            "count": len(lines),
            "ready_for_llm_finetuning": len(lines) >= 1000,
            "recommended_minimum": 1000,
            "jsonl": "\n".join(lines),
        }

    @staticmethod
    def _predict(s: LearningSignal, w: dict[str, float]) -> float:
        return (
            w["bias"]
            + w["mastery_gap"] * s.mastery_gap
            + w["mistake_pressure"] * s.mistake_pressure
            + w["cefr_alignment"] * s.cefr_alignment
            + w["recency_novelty"] * s.recency_novelty
        )

    @classmethod
    def _mse(cls, rows: list[LearningSignal], w: dict[str, float]) -> float:
        if not rows:
            return 0.0
        total = sum((cls._predict(s, w) - s.score_delta) ** 2 for s in rows)
        return total / len(rows)
