"""
CLI complet MYTOEFL Intelligence (Phases 1 → 6).

Commandes :
  python cli.py curriculum-info
  python cli.py analyze-profile [backup.json]
  python cli.py design-course --subskill coherence_connectors --level B2
  python cli.py design-exam --level B2 --domain writing
  python cli.py run-nightly [backup.json]
  python cli.py review-status
  python cli.py approve <item_id>
  python cli.py approve-all-verified
  python cli.py reject <item_id>
  python cli.py publish [--public-base-url https://...]
"""

from __future__ import annotations

import argparse
import json
from pathlib import Path

from agents.content_designer import ContentDesigner
from agents.exam_designer import ExamDesigner
from agents.learner_analyst import LearnerAnalyst
from orchestrator import MyToeflOrchestrator
from storage.review_queue import ReviewQueueStore

ROOT = Path(__file__).resolve().parent


def _load_backup_or_demo(path: Path | None) -> dict:
    if path and path.exists():
        return json.loads(path.read_text(encoding="utf-8"))
    return {
        "profile": {
            "name": "Candidat TOEFL",
            "level": "B1",
            "reading_score": 4.0,
            "listening_score": 3.0,
            "writing_score": 2.5,
            "speaking_score": 3.5,
            "target_score": 5.0,
        },
        "study_sessions": [],
        "mistake_log": [
            {"skill": "writing", "topic": "Despite vs Although", "question": "", "mastery_level": 0},
            {"skill": "writing", "topic": "Since vs For", "question": "", "mastery_level": 0},
        ],
    }


def main() -> None:
    parser = argparse.ArgumentParser(description="MYTOEFL Intelligence CLI (Phases 1–6)")
    sub = parser.add_subparsers(dest="cmd", required=True)

    sub.add_parser("curriculum-info", help="Affiche le référentiel 6 domaines × 24 sous-compétences")

    p_analyze = sub.add_parser("analyze-profile", help="Analyse un export JSON MYTOEFL")
    p_analyze.add_argument("backup_json", nargs="?", type=Path)

    p_course = sub.add_parser("design-course", help="Conçoit un cours ciblé -> pending_review")
    p_course.add_argument("--subskill", required=True)
    p_course.add_argument("--level", default=None)

    p_exam = sub.add_parser("design-exam", help="Conçoit un pack d'épreuves TOEFL 2026 -> pending_review")
    p_exam.add_argument("--level", default="B2")
    p_exam.add_argument("--domain", default="writing")
    p_exam.add_argument("--theme", default="Urban Sustainability & Science")

    p_nightly = sub.add_parser("run-nightly", help="Exécute la boucle nocturne complète -> pending_review")
    p_nightly.add_argument("backup_json", nargs="?", type=Path)

    sub.add_parser("review-status", help="Affiche l'état de la file de validation")

    p_approve = sub.add_parser("approve", help="Valide un élément par ID")
    p_approve.add_argument("item_id")

    sub.add_parser("approve-all-verified", help="Valide tous les éléments pending_review ayant passé le contrôle aveugle")

    p_reject = sub.add_parser("reject", help="Rejette un élément par ID")
    p_reject.add_argument("item_id")

    p_pub = sub.add_parser("publish", help="Publie les éléments validés dans dist/manifest.json + bundle")
    p_pub.add_argument("--out", type=Path, default=ROOT / "dist")
    p_pub.add_argument("--public-base-url", default="")

    args = parser.parse_args()

    if args.cmd == "curriculum-info":
        analyst = LearnerAnalyst()
        domains = analyst.curriculum["domains"]
        total_sub = sum(len(d["subskills"]) for d in domains.values())
        print(f"MYTOEFL Intelligence — {len(domains)} domaines, {total_sub} sous-compétences (TOEFL 2026 + A2–C1)")
        for dom in domains.values():
            print(f"\n[{dom['label_fr']}] ({dom['toefl_2026_format']})")
            for s in dom["subskills"]:
                print(f"  - {s['key']} ({s['cefr']}) : {s['label_fr']}")
        return

    if args.cmd == "analyze-profile":
        report = LearnerAnalyst().analyze_backup(_load_backup_or_demo(args.backup_json))
        print(json.dumps(report.model_dump(), ensure_ascii=False, indent=2))
        return

    if args.cmd == "design-course":
        item = ContentDesigner().design_and_stage_course(args.subskill, cefr_override=args.level)
        print(json.dumps(item.model_dump(), ensure_ascii=False, indent=2))
        return

    if args.cmd == "design-exam":
        items = ExamDesigner().design_and_stage_exam_pack(
            cefr_level=args.level,
            focus_domain=args.domain,
            theme=args.theme,
        )
        print(json.dumps([i.model_dump() for i in items], ensure_ascii=False, indent=2))
        return

    if args.cmd == "run-nightly":
        res = MyToeflOrchestrator().run_nightly_cycle(_load_backup_or_demo(args.backup_json))
        print(json.dumps(res, ensure_ascii=False, indent=2))
        return

    if args.cmd == "review-status":
        store = ReviewQueueStore()
        print(json.dumps({
            "summary": store.summary(),
            "items": [
                {
                    "id": i.id,
                    "type": i.item_type,
                    "title": i.title,
                    "level": i.cefr_level,
                    "score": i.evaluator_score,
                    "blind_ok": i.blind_check_passed,
                    "status": i.status,
                }
                for i in store.load_all()
            ],
        }, ensure_ascii=False, indent=2))
        return

    if args.cmd == "approve":
        print(f"Approved {args.item_id}: {ReviewQueueStore().set_status(args.item_id, 'approved')}")
        return

    if args.cmd == "approve-all-verified":
        store = ReviewQueueStore()
        count = 0
        for item in store.load_all():
            if item.status == "pending_review" and item.blind_check_passed:
                store.set_status(item.id, "approved")
                count += 1
        print(f"Approved {count} verified items.")
        return

    if args.cmd == "reject":
        print(f"Rejected {args.item_id}: {ReviewQueueStore().set_status(args.item_id, 'rejected')}")
        return

    if args.cmd == "publish":
        manifest = MyToeflOrchestrator().publish_approved_bundle(
            out_dir=args.out,
            public_base_url=args.public_base_url,
        )
        print(json.dumps(manifest, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
