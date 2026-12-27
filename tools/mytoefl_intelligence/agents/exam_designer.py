"""
MYTOEFL Intelligence — Specialist #4: Exam Designer (Python)

Conçoit des épreuves originales TOEFL iBT 2026 (Reading, Listening TTS,
Writing Discussion, Speaking Interview), les soumet à EvaluatorAgent,
et ne dépose en `pending_review` que les items qui passent le contrôle.
"""

from __future__ import annotations

import datetime as dt
from typing import Any

from agents.evaluator_agent import EvaluatorAgent
from agents.teacher_agent import TeacherAgent
from schemas.models import ReviewQueueItem
from storage.review_queue import ReviewQueueStore


class ExamDesigner:
    def __init__(
        self,
        teacher: TeacherAgent | None = None,
        evaluator: EvaluatorAgent | None = None,
        queue_store: ReviewQueueStore | None = None,
    ) -> None:
        self.teacher = teacher or TeacherAgent()
        self.evaluator = evaluator or EvaluatorAgent(self.teacher)
        self.queue = queue_store or ReviewQueueStore()

    def design_and_stage_exam_pack(
        self,
        cefr_level: str = "B2",
        focus_domain: str = "writing",
        theme: str = "Urban Sustainability & Science",
    ) -> list[ReviewQueueItem]:
        now = dt.datetime.now(dt.timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z")
        stamp = dt.datetime.now(dt.timezone.utc).strftime("%Y%m%d%H%M%S")

        prompt = (
            "You are the Exam Designer of MYTOEFL Intelligence (TOEFL iBT 2026 format, 100% original, never copy ETS).\n"
            f"Target CEFR: {cefr_level} | Focus domain: {focus_domain} | Theme: {theme}.\n"
            "Return ONLY valid raw JSON with keys: reading, listening, writing, speaking.\n"
            "- reading: {task_type, title, passage (90-120w), question, choices[4], answer, explanation (FR)}\n"
            "- listening: {task_type, title, script (85-115w TTS lecture), question, choices[4], answer, explanation (FR)}\n"
            "- writing: {title, time_minutes:10, min_words:100, professor, student1, student2, checklist[4]}\n"
            "- speaking: {topic, questions[4]}"
        )
        pack = self.teacher.call_gemini_json(prompt)
        if not isinstance(pack, dict):
            pack = self._fallback_pack(cefr_level, theme)

        staged: list[ReviewQueueItem] = []

        # 1. Reading
        r = pack.get("reading")
        if isinstance(r, dict):
            ev = self.evaluator.evaluate_mcq(r, "passage")
            if ev.recommendation == "stage":
                rid = f"exam-r-{stamp}"
                r["id"] = rid
                r["section"] = "reading_s2a" if cefr_level == "C1" else "reading_s1"
                item = ReviewQueueItem(
                    id=rid,
                    item_type="reading",
                    domain="reading",
                    cefr_level=cefr_level,
                    title=str(r.get("title", f"Reading 2026 ({cefr_level})")),
                    payload=r,
                    evaluator_score=ev.quality_score,
                    blind_check_passed=ev.blind_check_passed,
                    evaluator_notes=ev.notes,
                    status="pending_review",
                    created_at=now,
                )
                self.queue.stage_item(item)
                staged.append(item)

        # 2. Listening
        l_item = pack.get("listening")
        if isinstance(l_item, dict):
            ev = self.evaluator.evaluate_mcq(l_item, "script")
            if ev.recommendation == "stage":
                lid = f"exam-l-{stamp}"
                l_item["id"] = lid
                l_item["section"] = "listening_s2a" if cefr_level == "C1" else "listening_s1"
                item = ReviewQueueItem(
                    id=lid,
                    item_type="listening",
                    domain="listening",
                    cefr_level=cefr_level,
                    title=str(l_item.get("title", f"Listening 2026 ({cefr_level})")),
                    payload=l_item,
                    evaluator_score=ev.quality_score,
                    blind_check_passed=ev.blind_check_passed,
                    evaluator_notes=ev.notes,
                    status="pending_review",
                    created_at=now,
                )
                self.queue.stage_item(item)
                staged.append(item)

        # 3. Writing Discussion
        w = pack.get("writing")
        if isinstance(w, dict):
            ev = self.evaluator.evaluate_writing_discussion(w)
            if ev.recommendation == "stage":
                wid = f"exam-w-{stamp}"
                w["id"] = wid
                w["section"] = "writing_discussion"
                item = ReviewQueueItem(
                    id=wid,
                    item_type="writing",
                    domain="writing",
                    cefr_level=cefr_level,
                    title=str(w.get("title", f"Writing Discussion ({cefr_level})")),
                    payload=w,
                    evaluator_score=ev.quality_score,
                    blind_check_passed=ev.blind_check_passed,
                    evaluator_notes=ev.notes,
                    status="pending_review",
                    created_at=now,
                )
                self.queue.stage_item(item)
                staged.append(item)

        # 4. Speaking Interview
        s = pack.get("speaking")
        if isinstance(s, dict):
            ev = self.evaluator.evaluate_speaking_interview(s)
            if ev.recommendation == "stage":
                sid = f"exam-s-{stamp}"
                s["id"] = sid
                s["section"] = "speaking_interview"
                item = ReviewQueueItem(
                    id=sid,
                    item_type="speaking",
                    domain="speaking",
                    cefr_level=cefr_level,
                    title=f"Interview : {s.get('topic', theme)}",
                    payload=s,
                    evaluator_score=ev.quality_score,
                    blind_check_passed=ev.blind_check_passed,
                    evaluator_notes=ev.notes,
                    status="pending_review",
                    created_at=now,
                )
                self.queue.stage_item(item)
                staged.append(item)

        return staged

    @staticmethod
    def _fallback_pack(cefr_level: str, theme: str) -> dict[str, Any]:
        return {
            "reading": {
                "task_type": f"Read an Academic Passage ({cefr_level})",
                "title": f"Innovations in {theme}",
                "passage": (
                    "Recent urban engineering studies show that porous pavements allow rainwater to filter "
                    "directly into underground soil rather than overwhelming storm drains. By lowering surface "
                    "runoff volume by up to sixty percent during heavy storms, permeable surfaces reduce local "
                    "flooding while naturally recharging urban groundwater reserves."
                ),
                "question": "According to the passage, what are two benefits of porous pavements?",
                "choices": [
                    "Lowering flood risk and recharging groundwater",
                    "Eliminating winter snow and lowering bridge weight",
                    "Increasing vehicle speed and cutting asphalt cost",
                    "Blocking rainwater from entering soil layers",
                ],
                "answer": "Lowering flood risk and recharging groundwater",
                "explanation": "Le texte cite explicitement la réduction des inondations locales et la recharge des nappes souterraines.",
            },
            "listening": {
                "task_type": f"Listen to an Academic Talk ({cefr_level})",
                "title": "Lecture: Acoustic Design in Concert Halls",
                "script": (
                    "When acousticians design a symphony hall, they aim for a reverberation time of roughly "
                    "two seconds. If sound fades too quickly, instruments sound dry and disconnected; if it "
                    "lingers too long, rapid notes blur together. Curved wooden diffusers along the side walls "
                    "scatter sound waves evenly so listeners in the balcony hear the same warmth as those in front."
                ),
                "question": "Why do concert halls avoid excessively long reverberation times?",
                "choices": [
                    "Rapid musical notes become blurred together",
                    "Wooden walls cannot absorb loud brass instruments",
                    "Balcony listeners hear nothing at all",
                    "Musicians must play twice as slowly",
                ],
                "answer": "Rapid musical notes become blurred together",
                "explanation": "L'intervenant précise : 'if it lingers too long, rapid notes blur together'.",
            },
            "writing": {
                "title": "Academic Discussion: Open-Source Textbooks in Universities",
                "time_minutes": 10,
                "min_words": 100,
                "professor": (
                    "Professor Patel: Textbook costs have risen sharply over the past decade. Should universities "
                    "require introductory courses to adopt free, peer-reviewed open-source textbooks whenever available?"
                ),
                "student1": (
                    "Amara: Yes, open-source textbooks ensure every student starts the semester with full access "
                    "to readings, regardless of financial background."
                ),
                "student2": (
                    "Lucas: Commercial publishers often provide interactive problem sets and frequent updates that "
                    "volunteer-authored open textbooks struggle to maintain."
                ),
                "checklist": [
                    "Position claire dès la première phrase",
                    "Référence explicite à Amara ou Lucas",
                    "Argument personnel + exemple concret",
                    "Connecteurs C1 (However, Furthermore, Consequently)",
                ],
            },
            "speaking": {
                "topic": "Study Environments & Productivity",
                "questions": [
                    "Do you concentrate better in a silent library or a lively café? Explain why.",
                    "Describe a study habit that significantly improved your results in a difficult class.",
                    "Should universities offer quiet 24-hour study spaces during exam periods?",
                    "How do you think digital tools will change how students take notes in the future?",
                ],
            },
        }
