"""
MYTOEFL Intelligence — Specialist #1: Learner Analyst (Python)

Analyse un export JSON MYTOEFL (Profil Solo -> Exporter ma progression)
selon le référentiel curriculum_2026.yaml (6 domaines × 24 sous-compétences)
et produit un profil de maîtrise + les cibles prioritaires pour le générateur nocturne.
"""

from __future__ import annotations

from pathlib import Path
from typing import Any

import yaml

from schemas.models import (
    DomainSummary,
    MasteryProfileReport,
    PedagogicalRecommendation,
    SubskillMastery,
)

CURRICULUM_PATH = Path(__file__).resolve().parent.parent / "config" / "curriculum_2026.yaml"

CEFR_ORDER = {"A2": 1, "B1": 2, "B2": 3, "C1": 4, "C2": 5}


def _band_to_pct(band: float) -> float:
    return max(15.0, min(96.0, ((band - 1.0) / 5.0) * 81.0 + 15.0))


def _cefr_for_band(band: float) -> str:
    if band >= 6.0:
        return "C2"
    if band >= 5.0:
        return "C1"
    if band >= 4.0:
        return "B2"
    if band >= 3.0:
        return "B1"
    return "A2"


def _infer_subskill(skill: str, topic: str) -> str:
    lower = f"{skill} {topic}".lower()
    mapping = [
        (("complete the words", "c-test"), "complete_the_words"),
        (("daily life",), "daily_life_scanning"),
        (("inference", "rhetor"), "inference_rhetoric"),
        (("choose a response", "response"), "choose_response"),
        (("announcement",), "campus_announcement"),
        (("conversation",), "academic_conversation"),
        (("lecture", "talk", "listening"), "lecture_note_taking"),
        (("since", "for", "present perfect", "past", "temps"), "tenses_aspect"),
        (("despite", "although", "however", "connecteur", "connector"), "coherence_connectors"),
        (("inversion", "not only"), "c1_inversion_clauses"),
        (("svo", "ordre", "adverb"), "word_order_syntax"),
        (("preposition", "indénombrable", "information", "depend"), "prepositions_collocations"),
        (("build a sentence", "scrambled_sentence", "réflexe"), "build_a_sentence"),
        (("email",), "write_an_email"),
        (("discussion", "essay"), "academic_discussion"),
        (("repeat", "shadow"), "listen_and_repeat"),
        (("prononc", "pronunciation"), "pronunciation_rhythm"),
        (("interview", "speaking"), "interview_fluency"),
        (("synonym", "pairing"), "synonyms_paraphrase"),
        (("faux ami", "false friend"), "french_false_friends"),
        (("vocab", "word"), "academic_word_list"),
    ]
    for keywords, key in mapping:
        if any(k in lower for k in keywords):
            return key
    fallback = {
        "reading": "academic_main_idea",
        "listening": "lecture_note_taking",
        "writing": "build_a_sentence",
        "speaking": "interview_fluency",
        "vocabulary": "academic_word_list",
    }
    return fallback.get(skill.lower(), "tenses_aspect")


class LearnerAnalyst:
    def __init__(self, curriculum_path: Path = CURRICULUM_PATH) -> None:
        self.curriculum = yaml.safe_load(curriculum_path.read_text(encoding="utf-8"))

    def analyze_backup(self, backup: dict[str, Any]) -> MasteryProfileReport:
        profile = backup.get("profile", {}) or {}
        sessions = backup.get("study_sessions", []) or []
        mistakes = backup.get("mistake_log", []) or []

        name = str(profile.get("name") or "Candidat TOEFL")
        user_level = str(profile.get("level") or "B1")
        r_band = float(profile.get("reading_score") or 3.5)
        l_band = float(profile.get("listening_score") or 3.0)
        w_band = float(profile.get("writing_score") or 3.0)
        s_band = float(profile.get("speaking_score") or 3.0)
        target_band = float(profile.get("target_score") or 5.0)
        overall_band = round(((r_band + l_band + w_band + s_band) / 4.0) * 2) / 2.0

        baselines = {
            "reading": _band_to_pct(r_band),
            "listening": _band_to_pct(l_band),
            "writing": _band_to_pct(w_band),
            "speaking": _band_to_pct(s_band),
            "grammar": _band_to_pct((w_band + r_band) / 2.0),
            "vocabulary": _band_to_pct((r_band + l_band) / 2.0),
        }

        session_scores: dict[str, list[int]] = {}
        for s in sessions:
            key = _infer_subskill(str(s.get("skill", "")), str(s.get("topic", "")))
            session_scores.setdefault(key, []).append(int(s.get("score_percent", 75)))

        active_mistakes: dict[str, int] = {}
        for m in mistakes:
            if int(m.get("mastery_level", 0)) >= 3:
                continue
            key = _infer_subskill(
                str(m.get("skill", "")),
                f"{m.get('topic', '')} {m.get('question', '')}",
            )
            active_mistakes[key] = active_mistakes.get(key, 0) + 1

        u_rank = CEFR_ORDER.get(user_level, 2)
        domain_summaries: list[DomainSummary] = []

        for domain_key, dom_cfg in self.curriculum["domains"].items():
            sub_objs: list[SubskillMastery] = []
            for sub in dom_cfg["subskills"]:
                s_key = sub["key"]
                s_cefr = sub["cefr"]
                diff = CEFR_ORDER.get(s_cefr, 2) - u_rank
                offset = -14.0 if diff >= 2 else (-7.0 if diff == 1 else (6.0 if diff <= -1 else 0.0))
                base = baselines[domain_key] + offset

                scores = session_scores.get(s_key, [])
                err_cnt = active_mistakes.get(s_key, 0)
                pct = base * 0.45 + (sum(scores) / len(scores)) * 0.55 if scores else base
                pct = max(12.0, min(98.0, pct - err_cnt * 7.5))

                sub_objs.append(
                    SubskillMastery(
                        subskill_key=s_key,
                        domain=domain_key,
                        label_fr=sub["label_fr"],
                        cefr_level=s_cefr,
                        mastery_pct=round(pct, 1),
                        attempts=len(scores) + err_cnt,
                        active_mistakes=err_cnt,
                        confidence=round(min(0.98, 0.25 + (len(scores) + err_cnt) * 0.12), 2),
                    )
                )

            avg_dom = round(sum(s.mastery_pct for s in sub_objs) / len(sub_objs), 1)
            weakest = min(sub_objs, key=lambda x: x.mastery_pct)
            status = "Prioritaire" if avg_dom < 50 else ("À renforcer" if avg_dom < 70 else "Solide")
            domain_summaries.append(
                DomainSummary(
                    domain=domain_key,
                    label_fr=dom_cfg["label_fr"],
                    mastery_pct=avg_dom,
                    status_fr=status,
                    weakest_subskill=weakest.subskill_key,
                    subskills=sub_objs,
                )
            )

        ordered = sorted(domain_summaries, key=lambda d: d.mastery_pct)
        recs = [
            PedagogicalRecommendation(
                priority=1,
                domain=ordered[0].domain,
                subskill_key=ordered[0].weakest_subskill,
                title_fr=f"Priorité n°1 : {ordered[0].label_fr} ({ordered[0].mastery_pct:.0f} %)",
                reason_fr=f"Domaine le plus faible (axe : {ordered[0].weakest_subskill}).",
                recommended_action="course_and_targeted_drills",
            ),
            PedagogicalRecommendation(
                priority=2,
                domain=ordered[1].domain,
                subskill_key=ordered[1].weakest_subskill,
                title_fr=f"Priorité n°2 : {ordered[1].label_fr} ({ordered[1].mastery_pct:.0f} %)",
                reason_fr=f"Renforcement régulier nécessaire sur {ordered[1].weakest_subskill}.",
                recommended_action="guided_practice",
            ),
            PedagogicalRecommendation(
                priority=3,
                domain=ordered[-1].domain,
                subskill_key=ordered[-1].weakest_subskill,
                title_fr=f"Défi C1 : {ordered[-1].label_fr} ({ordered[-1].mastery_pct:.0f} %)",
                reason_fr="Domaine solide : monter en difficulté vers le niveau C1.",
                recommended_action="advanced_exam_task",
            ),
        ]

        nightly_targets = [
            {
                "domain": d.domain,
                "subskill": d.weakest_subskill,
                "target_cefr": user_level if d.mastery_pct < 60 else "C1",
                "mode": "remediation" if d.mastery_pct < 55 else "progression",
            }
            for d in ordered[:3]
        ]

        overall_pct = round(sum(d.mastery_pct for d in domain_summaries) / len(domain_summaries), 1)
        return MasteryProfileReport(
            learner_name=name,
            estimated_cefr=_cefr_for_band(overall_band),
            estimated_band_6=overall_band,
            target_band_6=target_band,
            overall_mastery_pct=overall_pct,
            domains=domain_summaries,
            recommendations=recs,
            nightly_generation_targets=nightly_targets,
        )
