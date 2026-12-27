# MYTOEFL Intelligence — Plateforme Complète (Phases 1 → 6)

Moteur pédagogique multi-spécialistes indépendant de Flutter (`Autonome avec validation`, `TOEFL iBT 2026 + A2–C1`, `Cron nocturne`).

## Les 6 Spécialistes
1. **Learner Analyst** (`agents/learner_analyst.py`) : profil 6 domaines × 24 sous-compétences.
2. **Teacher Agent** (`agents/teacher_agent.py`) : explications FR/EN, exemples et pièges francophones.
3. **Content Designer** (`agents/content_designer.py`) : cours complets A2–C1 + quiz.
4. **Exam Designer** (`agents/exam_designer.py`) : épreuves originales TOEFL iBT 2026 (R·L·W·S).
5. **Evaluator Agent** (`agents/evaluator_agent.py`) : contrôle structurel + **résolution à l'aveugle** (*Zero Self-Grading*).
6. **Learning Agent + Ranker** (`agents/learning_agent.py`, `ml/content_ranker.py`) : priorisation adaptative entraînable.

## Commandes CLI

```bash
cd tools/mytoefl_intelligence
pip install -r requirements.txt

# 1. Cycle nocturne complet (dépose les contenus vérifiés en pending_review)
python cli.py run-nightly

# 2. Consulter la file de validation
python cli.py review-status

# 3. Valider et publier le bundle synchronisable dans MYTOEFL
python cli.py approve-all-verified
python cli.py publish --public-base-url https://<user>.github.io/mytoefl-resources
```
