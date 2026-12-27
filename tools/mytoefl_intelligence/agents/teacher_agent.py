"""
MYTOEFL Intelligence — Specialist #2: Teacher Agent (Python)

Fournit des explications pédagogiques structurées en français, des exemples
anglais C1/B2 et les pièges francophones typiques pour une sous-compétence donnée.
"""

from __future__ import annotations

import json
import os
import re
from typing import Any


class TeacherAgent:
    def build_explanation_prompt(
        self,
        subskill_key: str,
        label_fr: str,
        domain: str,
        cefr_level: str,
        target_band: float,
    ) -> str:
        return (
            "Tu es le Teacher Agent & Content Designer de MYTOEFL (TOEFL iBT 2026 + anglais A2–C1).\n"
            f"Conçois un cours complet en français pour un élève francophone sur : {label_fr} "
            f"(subskill={subskill_key}, domain={domain}, level={cefr_level}, target_band={target_band}).\n"
            "Réponds UNIQUEMENT en JSON valide (sans markdown) avec les clés :\n"
            "title, duration_min, summary, objectives (2-3 items), prerequisites (1-2 items), "
            "rule_fr, examples_en (3 phrases anglaises naturelles avec note FR), toefl_trap, "
            "quiz (3 questions avec question, choices [4 choix distincts], answer [chaîne exacte], explanation [FR])."
        )

    def call_gemini_json(self, prompt: str, model: str = "gemini-2.5-flash-lite") -> dict[str, Any] | list[Any] | None:
        api_key = os.getenv("GEMINI_API_KEY", "").strip()
        if not api_key:
            return None
        try:
            from google import genai  # type: ignore

            client = genai.Client(api_key=api_key)
            resp = client.models.generate_content(model=model, contents=prompt)
            raw = (resp.text or "").strip()
            raw = re.sub(r"^```(?:json)?\s*|\s*```$", "", raw).strip()
            return json.loads(raw)
        except Exception as exc:
            print(f"[TeacherAgent] Gemini call skipped/failed: {exc}")
            return None
