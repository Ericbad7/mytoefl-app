"""
Unified pre-publication psychometric & ETS 2026 quality gate for all AI-generated
and fallback items in MYTOEFL AI ENGINE (ContentGenerator, ExamDesigner, TopicToToefl).
"""

from __future__ import annotations

import random
import re
from dataclasses import dataclass, field
from typing import Any

BLATANT_NONWORDS = re.compile(
    r"\b(despite of|studys|watchs|buyed|seed|badder|easyer|cans|advices|"
    r"informations|i am agree|doesn't watching|don't watching|don't can|"
    r"no can|not can|will to|wills|boxs|boxies|unprecedent|did we observed|"
    r"been publish|if were|hereinafter|notwithstanding)\b",
    re.I,
)

EXTREME_QUALIFIERS = re.compile(
    r"\b(never|always|every|all|no one|completely|permanently|exclusively|"
    r"entirely|immediately|impossible|useless)\b",
    re.I,
)

STOPWORDS = {
    "the", "a", "an", "to", "of", "in", "on", "at", "for", "with", "by", "from",
    "is", "are", "was", "were", "be", "been", "being", "it", "its", "this", "that",
    "and", "or", "but", "as", "if", "not", "no", "so", "do", "does", "did", "have",
    "has", "had", "can", "could", "will", "would", "should", "may", "might", "must",
    "they", "them", "their", "we", "our", "you", "your", "he", "she", "his", "her",
}


@dataclass
class ItemQualityVerdict:
    passed: bool
    blockers: list[str] = field(default_factory=list)
    warnings: list[str] = field(default_factory=list)

    @property
    def summary_fr(self) -> str:
        if self.passed and not self.warnings:
            return "Contrôle psychométrique OK."
        if self.passed:
            return f"OK avec avertissement(s) : {' · '.join(self.warnings)}"
        return f"Rejet psychométrique : {' · '.join(self.blockers)}"


def _content_tokens(text: str) -> set[str]:
    return {
        w
        for w in re.findall(r"[a-z]+", text.lower())
        if len(w) >= 3 and w not in STOPWORDS
    }


def check_mcq(
    *,
    question: str,
    choices: list[Any],
    answer: str,
    support_text: str = "",
    task_type: str = "",
) -> ItemQualityVerdict:
    blockers: list[str] = []
    warnings: list[str] = []

    q = str(question or "").strip()
    ans = str(answer or "").strip()
    if "complete the word" in str(task_type or "").lower():
        blockers.append("Faux QCM Complete the Words interdit (format ETS = saisie tapée)")
    if len(q) < 8:
        blockers.append("Énoncé trop court")
    if not isinstance(choices, list) or len(choices) != 4:
        blockers.append("Exactement 4 choix requis")
        return ItemQualityVerdict(passed=False, blockers=blockers, warnings=warnings)

    clean = [str(c).strip() for c in choices]
    if any(not c for c in clean):
        blockers.append("Choix vide détecté")
    if len({c.lower() for c in clean}) != 4:
        blockers.append("Choix dupliqués détectés")
    if ans not in clean:
        blockers.append("Clé de réponse absente des 4 choix")
        return ItemQualityVerdict(passed=False, blockers=blockers, warnings=warnings)

    distractors = [c for c in clean if c != ans]
    mean_dist = sum(len(c) for c in distractors) / 3.0
    max_dist = max(len(c) for c in distractors)

    if len(ans) > max_dist and len(ans) >= 25 and len(ans) > 1.50 * max(1.0, mean_dist):
        blockers.append(
            f"Biais de longueur excessif ({len(ans)} car. vs moy. {mean_dist:.0f})"
        )

    if BLATANT_NONWORDS.search(" ".join(distractors)):
        blockers.append("Distracteur non-mot ou grossièrement agrammatical détecté")

    ext_dist = sum(1 for d in distractors if EXTREME_QUALIFIERS.search(d))
    ext_ans = 1 if EXTREME_QUALIFIERS.search(ans) else 0
    if ext_dist >= 2 and ext_ans == 0:
        blockers.append("Biais de qualifieurs extrêmes dans les distracteurs")

    if len(str(support_text or "").strip()) > 40:
        st = _content_tokens(support_text)

        def ov(s: str) -> float:
            ct = _content_tokens(s)
            return len(ct & st) / max(1, len(ct))

        if ov(ans) >= 0.70 and max(ov(d) for d in distractors) <= 0.35:
            warnings.append("Recopie lexicale forte dans la clé")

    return ItemQualityVerdict(
        passed=not blockers,
        blockers=blockers,
        warnings=warnings,
    )


def check_ctest_blank(
    *,
    prefix: str,
    answer: str,
    sentence: str = "",
) -> ItemQualityVerdict:
    blockers: list[str] = []
    pref = str(prefix or "").strip()
    full = str(answer or "").strip()
    if len(full) < 4 or not pref:
        return ItemQualityVerdict(passed=False, blockers=["Mot C-Test trop court ou préfixe vide"])
    if not full.lower().startswith(pref.lower()):
        blockers.append(f"Le préfixe '{pref}' ne correspond pas au mot '{full}'")
    expected_pref = len(full) // 2
    if len(pref) != expected_pref:
        blockers.append(
            f"Découpe non ETS pour '{full}' ({len(pref)} lettres montrées, attendu {expected_pref})"
        )
    if sentence:
        expected_missing = len(full) - len(pref)
        token = f"{pref}{'_' * expected_missing}"
        if token.lower() not in sentence.lower():
            blockers.append(f"Nombre de tirets bas incohérent pour '{full}' (attendu {token})")
    return ItemQualityVerdict(passed=not blockers, blockers=blockers)


def shuffle_mcq_choices(item: dict[str, Any], rng: random.Random | None = None) -> dict[str, Any]:
    """Return a shallow copy of an MCQ dict with shuffled choices."""
    out = dict(item)
    choices = out.get("choices")
    if isinstance(choices, list) and len(choices) == 4:
        r = rng or random
        shuffled = list(choices)
        r.shuffle(shuffled)
        out["choices"] = shuffled
    return out
