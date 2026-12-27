# MYTOEFL Resource Scraper & Intelligence Pipeline

Pipeline Python indépendant pour alimenter la base documentaire hors-ligne (**SQLite v5**) de MYTOEFL.

## Installation

```bash
cd tools/resource_scraper
python -m venv .venv
.venv\Scripts\activate
pip install -r requirements.txt
```

## Option A — Collecte centralisée (Recommandée, zéro serveur permanent)

1. Configure tes sources autorisées dans `config/sources.yaml`.
2. (Optionnel) Exporte `GEMINI_API_KEY` pour la classification & synthèse FR par Gemini.
3. Lance la collecte :

```bash
python pipeline.py --public-base-url https://<ton-user>.github.io/mytoefl-resources
```

Cela génère `dist/manifest.json` et `dist/bundle_<version>.json`.
Publie le dossier `dist/` sur GitHub Pages / GitHub Releases, puis renseigne l'URL de `manifest.json` dans **MYTOEFL → Profil → Base documentaire & Synchronisation**.

## Option B — Micro-API ponctuelle (FastAPI, protégée par allowlist + anti-SSRF)

```bash
uvicorn api_server:app --host 0.0.0.0 --port 8000
```

Renseigne l'adresse `http://<ip-locale>:8000` dans **MYTOEFL → Profil → Base documentaire & Synchronisation** (champ Option B).
