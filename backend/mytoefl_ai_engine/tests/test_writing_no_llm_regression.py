"""Non-regression tests: offline backend Writing grader MUST NEVER emit a /6 score."""

from __future__ import annotations

import sys
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

BACKEND_ROOT = Path(__file__).resolve().parents[1]
if str(BACKEND_ROOT) not in sys.path:
    sys.path.insert(0, str(BACKEND_ROOT))

from app.config import EngineSettings
from app.main import create_app
from app.providers.llm_provider import ProviderRegistry

PROMPT = (
    "Professor Evans: Should universities encourage guided use of AI tools in coursework, "
    "or prohibit them to protect independent thinking?\n"
    "Elena: Universities should teach responsible AI use because verifying AI outputs is essential.\n"
    "Marcus: Relying on AI early weakens critical thinking and original writing skills."
)

SIX_BENCHMARK_ESSAYS: dict[str, str] = {
    "1_excellente_c1": (
        "I largely agree with Elena that universities should integrate guided AI use into coursework "
        "rather than impose an outright ban, although Marcus raises a legitimate concern about dependency. "
        "First, prohibiting AI tools pushes usage underground and deprives students of ethical training. "
        "For example, in my engineering seminars, students asked to critique AI-generated summaries "
        "developed sharper analytical judgment. However, first-year foundational writing courses should "
        "retain supervised AI-free assessments so learners build independent reasoning first. "
        "Consequently, a tiered curriculum balances academic rigor with workplace readiness."
    ),
    "2_moyenne_b1": (
        "I think Elena is right because AI is very useful for students today. In my university many people "
        "use AI to find ideas and check grammar. However, Marcus also have a good point because if you use "
        "AI too much you cannot think by yourself. I am agree that teachers should give clear rules. "
        "For example, students can use AI for brainstorming, but they must write the final essay alone. "
        "Therefore, universities should allow AI with some limits so students can learn well."
    ),
    "3_hors_sujet_recette": (
        "Although many people believe traditional cooking takes too much time, preparing a delicious West "
        "African jollof rice requires patience and quality ingredients. First, you must wash the rice "
        "thoroughly and fry fresh tomatoes, onions, and red peppers in hot oil. However, adding smoked "
        "spices early enhances the aroma significantly. Furthermore, simmering the mixture slowly prevents "
        "the grains from sticking. Moreover, despite the extra effort involved, homemade jollof rice "
        "remains superior to fast food. Therefore, for instance, families gather every Sunday to share it."
    ),
    "4_apprise_par_coeur": (
        "In today's rapidly evolving modern society, this controversial issue has sparked heated debate "
        "among scholars and citizens alike. On the one hand, proponents argue that the advantages far "
        "outweigh the disadvantages. Furthermore, from an economic and social perspective, adopting "
        "progressive policies fosters innovation and sustainable growth. However, opponents maintain that "
        "such measures may entail unforeseen consequences. Moreover, despite these valid concerns, I firmly "
        "believe that a balanced approach is paramount. Therefore, consequently, although challenges remain, "
        "society must embrace pragmatic solutions for generations to come."
    ),
    "5_excellente_hors_sujet": (
        "Marine biodiversity is facing an unprecedented ecological bottleneck driven by ocean warming, "
        "acidification, and industrial overfishing. Although international treaties have designated "
        "thousands of marine protected areas over the past two decades, enforcement across remote pelagic "
        "zones remains severely underfunded. Consequently, satellite vessel-tracking technologies combined "
        "with port-state inspections represent the most viable path toward halting illegal trawling. "
        "Furthermore, restoring coastal mangrove ecosystems simultaneously sequesters atmospheric carbon "
        "and shelters juvenile fish populations, proving that targeted conservation yields measurable "
        "economic dividends for coastal communities."
    ),
    "6_recopie_consigne": (
        "Many universities are debating whether students should be permitted to use AI assistants when "
        "brainstorming and revising essays. Should universities encourage guided use of AI tools in "
        "coursework, or prohibit them to protect independent thinking? Elena says universities should teach "
        "students how to use AI responsibly because verifying and critiquing AI outputs is essential in "
        "modern careers. Marcus says while AI can save time, relying on it early weakens critical thinking "
        "and original writing skills, so students should first master structuring arguments on their own."
    ),
}


@pytest.mark.parametrize("case_name,essay", list(SIX_BENCHMARK_ESSAYS.items()))
def test_offline_writing_never_returns_band_for_any_of_six_essays(
    tmp_path: Path,
    case_name: str,
    essay: str,
) -> None:
    cfg = EngineSettings(
        database_url=f"sqlite:///{(tmp_path / f'{case_name}.db').as_posix()}",
        api_token="",
    )
    client = TestClient(create_app(settings=cfg, llm_registry=ProviderRegistry([])))

    res = client.post(
        "/v1/evaluate/open",
        json={
            "learner_id": f"tester-{case_name}",
            "skill": "writing",
            "prompt": PROMPT,
            "response_text": essay,
            "cefr_level": "B2",
        },
    )
    assert res.status_code == 200
    body = res.json()
    assert body["provider_used"] == "offline_deterministic"
    assert body["score_estimable"] is False
    assert body["estimated_band"] is None
    assert body["rubric"]["estimated_band"] is None
    assert "offline_notice_fr" in body["rubric"]
    assert len(body["rubric"]["criteria"]) == 4
    for crit in body["rubric"]["criteria"]:
        assert crit["score_out_of_6"] is None
        assert crit["evaluated"] is False


def test_legacy_not_null_ai_evaluations_table_migrates_safely_for_null_band(tmp_path: Path) -> None:
    """Simulates an already-deployed database where `ai_evaluations.estimated_band` was NOT NULL."""
    import sqlite3

    db_path = tmp_path / "legacy_prod.db"
    conn = sqlite3.connect(db_path)
    conn.execute(
        """
        CREATE TABLE ai_evaluations (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            learner_id VARCHAR(64) NOT NULL,
            skill VARCHAR(32) NOT NULL,
            estimated_band FLOAT NOT NULL,
            acoustic_evaluated BOOLEAN NOT NULL DEFAULT 0,
            rubric_json TEXT NOT NULL,
            provider_used VARCHAR(64) NOT NULL DEFAULT 'offline',
            created_at DATETIME
        )
        """
    )
    conn.execute(
        """
        INSERT INTO ai_evaluations
            (learner_id, skill, estimated_band, acoustic_evaluated, rubric_json, provider_used)
        VALUES ('legacy-user', 'speaking', 4.0, 0, '{}', 'offline_deterministic')
        """
    )
    conn.commit()
    conn.close()

    cfg = EngineSettings(
        database_url=f"sqlite:///{db_path.as_posix()}",
        api_token="",
    )
    client = TestClient(create_app(settings=cfg, llm_registry=ProviderRegistry([])))

    res = client.post(
        "/v1/evaluate/open",
        json={
            "learner_id": "new-user",
            "skill": "writing",
            "prompt": PROMPT,
            "response_text": SIX_BENCHMARK_ESSAYS["3_hors_sujet_recette"],
            "cefr_level": "B2",
        },
    )
    assert res.status_code == 200
    assert res.json()["estimated_band"] is None

    # Verify legacy row is preserved AND new NULL row was persisted cleanly
    check = sqlite3.connect(db_path)
    rows = check.execute(
        "SELECT learner_id, estimated_band FROM ai_evaluations ORDER BY id ASC"
    ).fetchall()
    check.close()
    assert rows == [("legacy-user", 4.0), ("new-user", None)]
