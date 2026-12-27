"""
MYTOEFL Intelligence — Phase 5: Lightweight Adaptive Content Ranker (Python)

Modèle de classement léger entraînable sur l'historique réel d'apprentissage
(sans dépendance lourde obligatoire) qui classe les sous-compétences / contenus
selon leur gain pédagogique attendu.
"""

from __future__ import annotations

import json
import math
from dataclasses import dataclass
from pathlib import Path
from typing import Any

DEFAULT_WEIGHTS_PATH = Path(__file__).resolve().parent.parent / "staging" / "ranker_weights.json"


@dataclass
class ContentCandidate:
    subskill_key: str
    domain: str
    cefr_level: str
    mastery_gap: float        # (100 - mastery_pct) / 100
    mistake_pressure: float   # min(1.0, active_mistakes / 5.0)
    quality_score: float      # 0..1
    cefr_alignment: float     # 0..1 (1 = exact level match)
    recency_novelty: float    # 0..1 (1 = not practiced recently)


class AdaptiveContentRanker:
    """
    Logistic-scored pedagogical ranker with online gradient update from observed
    score improvements (post_score - pre_score).
    """

    DEFAULT_WEIGHTS = {
        "bias": -0.4,
        "mastery_gap": 2.1,
        "mistake_pressure": 1.6,
        "quality_score": 0.9,
        "cefr_alignment": 0.8,
        "recency_novelty": 0.6,
    }

    def __init__(self, weights_path: Path = DEFAULT_WEIGHTS_PATH) -> None:
        self.weights_path = weights_path
        self.weights = dict(self.DEFAULT_WEIGHTS)
        if self.weights_path.exists():
            try:
                loaded = json.loads(self.weights_path.read_text(encoding="utf-8"))
                if isinstance(loaded, dict):
                    self.weights.update({k: float(v) for k, v in loaded.items()})
            except Exception:
                pass

    def score(self, c: ContentCandidate) -> float:
        z = (
            self.weights["bias"]
            + self.weights["mastery_gap"] * c.mastery_gap
            + self.weights["mistake_pressure"] * c.mistake_pressure
            + self.weights["quality_score"] * c.quality_score
            + self.weights["cefr_alignment"] * c.cefr_alignment
            + self.weights["recency_novelty"] * c.recency_novelty
        )
        return round(1.0 / (1.0 + math.exp(-z)), 4)

    def rank(self, candidates: list[ContentCandidate]) -> list[tuple[ContentCandidate, float]]:
        scored = [(c, self.score(c)) for c in candidates]
        scored.sort(key=lambda pair: pair[1], reverse=True)
        return scored

    def fit_from_outcomes(self, outcomes: list[dict[str, Any]], lr: float = 0.08, epochs: int = 25) -> dict[str, float]:
        """Updates feature weights from real observed learning outcomes (label: 1 if score improved >= 10%, else 0)."""
        if not outcomes:
            return self.weights
        for _ in range(epochs):
            for row in outcomes:
                y = 1.0 if float(row.get("score_delta", 0.0)) >= 10.0 else 0.0
                c = ContentCandidate(
                    subskill_key=str(row.get("subskill_key", "")),
                    domain=str(row.get("domain", "writing")),
                    cefr_level=str(row.get("cefr_level", "B2")),
                    mastery_gap=float(row.get("mastery_gap", 0.5)),
                    mistake_pressure=float(row.get("mistake_pressure", 0.2)),
                    quality_score=float(row.get("quality_score", 0.9)),
                    cefr_alignment=float(row.get("cefr_alignment", 0.8)),
                    recency_novelty=float(row.get("recency_novelty", 0.7)),
                )
                pred = self.score(c)
                err = y - pred
                self.weights["bias"] += lr * err
                self.weights["mastery_gap"] += lr * err * c.mastery_gap
                self.weights["mistake_pressure"] += lr * err * c.mistake_pressure
                self.weights["quality_score"] += lr * err * c.quality_score
                self.weights["cefr_alignment"] += lr * err * c.cefr_alignment
                self.weights["recency_novelty"] += lr * err * c.recency_novelty

        self.weights_path.parent.mkdir(parents=True, exist_ok=True)
        self.weights_path.write_text(json.dumps(self.weights, indent=2), encoding="utf-8")
        return self.weights
