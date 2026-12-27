# MYTOEFL AI ENGINE — Backend Pédagogique Central

Moteur central Python + FastAPI coordonnant les 7 services spécialisés de MYTOEFL :
1. **Learner Intelligence** (`app/services/learner_intelligence.py`) — Profil statistique 24 sous-compétences Pré-A1→C1 avec graphe de prérequis.
2. **AI Teacher** (`app/services/ai_teacher.py`) — Professeur bilingue calibré par niveau CECRL + cartes de leçons structurées.
3. **Content Generator** (`app/services/content_generator.py`) — Génération d'unités pédagogiques complètes + 5 exercices progressifs, systématiquement mis en file `content_quality_reviews`.
4. **Exam Designer** (`app/services/exam_designer.py`) — Épreuves conformes au référentiel versionné `ETS_TOEFL_iBT_2026_01`.
5. **AI Evaluator** (`app/services/ai_evaluator.py`) — Correction déterministe des QCM + grille analytique 4 critères Writing/Speaking (avec distinction claire de `acoustic_evaluated` et mention *non officielle ETS*).
6. **Adaptive Learning** (`app/services/adaptive_learning.py`) — Plan d'étude personnalisé tenant compte des erreurs récentes (`mistake_log`), des prérequis et de la date d'examen (`J-XX`).
7. **Research Agent** (`app/services/research_agent.py`) — Nettoyage HTML, filtrage anti-injection de prompt, traçabilité licence/provenance et RAG local.

## Démarrage local rapide (SQLite, zéro configuration)

```bash
cd backend/mytoefl_ai_engine
pip install -r requirements.txt
uvicorn app.main:app --host 0.0.0.0 --port 8000 --reload
```

## Démarrage production (Docker + PostgreSQL pgvector + Redis)

```bash
cd backend/mytoefl_ai_engine
GEMINI_API_KEY=votre_cle MYTOEFL_API_TOKEN=votre_token docker compose up --build
```

## Connexion depuis l'application Flutter MYTOEFL

Ouvrir **Profil Solo → Moteur IA Distant (MYTOEFL AI Engine)**, saisir l'URL HTTPS (ex. `http://192.168.1.20:8000` en réseau local ou votre domaine HTTPS en production) et votre jeton Bearer optionnel, puis cliquer sur **Tester la connexion**.
Si le serveur est injoignable ou non configuré, MYTOEFL continue de fonctionner à 100 % hors ligne sur SQLite.

## Apprentissage continu & entraînement planifié

Le moteur apprend automatiquement à partir des résultats réels des apprenants (sans jamais s'entraîner sur ses propres sorties non vérifiées) :
- **BKT (Bayesian Knowledge Tracing)** : affine la probabilité de maîtrise de chaque sous-compétence (`app/services/learner_intelligence.py`).
- **Calibration Elo / IRT** : ajuste la vraie difficulté de chaque exercice à chaque réponse soumise (`POST /v1/exercises/submit`) et signale les questions anormales (`GET /v1/ml/calibrations?anomalies_only=true`).
- **Entraînement versionné anti-régression** : `POST /v1/ml/train` ou exécution nocturne automatisée :

```bash
cd backend/mytoefl_ai_engine
python scripts/nightly_train.py
```

- **Export SFT JSONL (futur fine-tuning LLM)** : `GET /v1/ml/export-dataset` (filtre uniquement les exemples avec vote 👍 et progression mesurée).

