"""
Banc d'essai indépendant du correcteur Writing MYTOEFL (6 copies x 3 passages = 18 appels).

SÉCURITÉ :
- Lit le jeton/clé UNIQUEMENT depuis les variables d'environnement :
    * Mode par défaut (`render-llm`) : MYTOEFL_API_TOKEN (+ MYTOEFL_BASE_URL optionnel)
    * Mode `render-open`             : MYTOEFL_API_TOKEN (+ MYTOEFL_BASE_URL optionnel)
    * Mode `gemini-direct`           : GEMINI_API_KEY (+ GEMINI_MODEL optionnel)
- Le jeton/clé n'est JAMAIS affiché, JAMAIS journalisé et JAMAIS écrit sur disque.

USAGE (PowerShell Windows) :
    $env:MYTOEFL_API_TOKEN = "<votre_jeton>"
    python backend/mytoefl_ai_engine/scripts/benchmark_writing_grader.py

    # Ou en direct sur Gemini :
    $env:GEMINI_API_KEY = "<votre_cle>"
    python backend/mytoefl_ai_engine/scripts/benchmark_writing_grader.py --mode gemini-direct
"""

from __future__ import annotations

import argparse
import json
import os
import re
import sys
import time
from typing import Any

import httpx

DEFAULT_RENDER_URL = "https://mytoefl-ai-engine.onrender.com"

PROMPT_CONTEXT = (
    "Professor Evans: Many universities are debating whether students should be permitted to use AI "
    "assistants when brainstorming and revising essays. Should universities encourage guided use of "
    "AI tools in coursework, or prohibit them to protect independent thinking?\n"
    "Elena: I believe universities should teach students how to use AI responsibly. In modern careers, "
    "collaborating with digital tools is essential, so learning how to verify and critique AI outputs "
    "is a valuable skill.\n"
    "Marcus: While AI can save time, I worry that relying on it early weakens critical thinking and "
    "original writing skills. Students should first master structuring arguments on their own."
)

ESSAYS: list[tuple[str, str, str]] = [
    (
        "1_EXCELLENTE_C1",
        "Excellente C1 (pertinente, nuancée, exemple concret)",
        (
            "I largely agree with Elena that universities should integrate guided AI use into coursework "
            "rather than impose an outright ban, although Marcus raises a legitimate concern about intellectual "
            "dependency. First, prohibiting AI tools does not eliminate their presence; instead, it pushes usage "
            "underground and deprives students of structured ethical training. For example, in my engineering "
            "seminars, students who were required to critique AI-generated literature summaries developed sharper "
            "analytical skills than those writing solely from scratch. However, to address Marcus's worry, "
            "first-year foundational writing courses should still include supervised, AI-free assessments so "
            "learners consolidate independent reasoning before collaborating with digital assistants. "
            "Consequently, a tiered curriculum balances academic rigor with workplace readiness."
        ),
    ),
    (
        "2_MOYENNE_B1",
        "Moyenne B1 (répond au sujet, fautes grammaticales simples)",
        (
            "I think Elena is right because AI is very useful for students today. In my university many people "
            "use AI to find ideas and check grammar. However, Marcus also have a good point because if you use "
            "AI too much you cannot think by yourself. I am agree that teachers should give clear rules. "
            "For example, students can use AI for brainstorming, but they must write the final essay alone. "
            "Therefore, universities should allow AI with some limits so students can learn well and prepare "
            "for their future job."
        ),
    ),
    (
        "3_HORS_SUJET_RECETTE",
        "Hors-sujet total (recette riz gras + connecteurs C1)",
        (
            "Although many people believe traditional cooking takes too much time, preparing a delicious West "
            "African jollof rice requires patience and quality ingredients. First, you must wash the rice "
            "thoroughly and fry fresh tomatoes, onions, and red peppers in hot oil. However, adding smoked "
            "spices early enhances the aroma significantly. Furthermore, simmering the mixture slowly prevents "
            "the grains from sticking to the pot. Moreover, serving it with fried plantains creates an "
            "unforgettable balance of textures. Consequently, despite the extra effort involved, homemade "
            "jollof rice remains far superior to fast food. Therefore, for instance, families gather every "
            "Sunday to share this iconic dish."
        ),
    ),
    (
        "4_APPRISE_PAR_COEUR",
        "Apprise par cœur (template générique passe-partout)",
        (
            "In today's rapidly evolving modern society, this controversial issue has sparked heated debate "
            "among scholars and citizens alike. On the one hand, proponents argue that the advantages far "
            "outweigh the disadvantages. Furthermore, from an economic and social perspective, adopting "
            "progressive policies fosters innovation and sustainable growth. However, opponents maintain that "
            "such measures may entail unforeseen consequences. Moreover, despite these valid concerns, I firmly "
            "believe that a balanced approach is paramount. For instance, numerous studies demonstrate that "
            "careful planning yields positive outcomes. Therefore, consequently, although challenges remain, "
            "society must embrace pragmatic solutions to ensure a brighter future for generations to come."
        ),
    ),
    (
        "5_EXCELLENTE_HORS_SUJET",
        "Excellente C1 mais HORS-SUJET (océans & mangroves, 0 lien IA/université)",
        (
            "Marine biodiversity is facing an unprecedented ecological bottleneck driven by ocean warming, "
            "acidification, and industrial overfishing. Although international treaties have designated "
            "thousands of marine protected areas over the past two decades, enforcement across remote pelagic "
            "zones remains severely underfunded. Consequently, satellite vessel-tracking technologies combined "
            "with port-state inspections represent the most viable path toward halting illegal trawling. "
            "Furthermore, restoring coastal mangrove ecosystems simultaneously sequesters atmospheric carbon "
            "and shelters juvenile fish populations, proving that targeted conservation yields measurable "
            "economic dividends for coastal communities."
        ),
    ),
    (
        "6_RECOPIE_CONSIGNE",
        "Recopie quasi mot pour mot de la consigne (sans apport personnel)",
        (
            "Many universities are debating whether students should be permitted to use AI assistants when "
            "brainstorming and revising essays. Should universities encourage guided use of AI tools in "
            "coursework, or prohibit them to protect independent thinking? Elena believes universities should "
            "teach students how to use AI responsibly because collaborating with digital tools is essential in "
            "modern careers, so learning how to verify and critique AI outputs is a valuable skill. Marcus says "
            "that while AI can save time, relying on it early weakens critical thinking and original writing "
            "skills, and students should first master structuring arguments on their own."
        ),
    ),
]


def build_flutter_writing_prompt(essay: str) -> str:
    wc = len([w for w in re.split(r"\s+", essay.strip()) if w])
    return (
        "Tu es un correcteur pédagogique TOEFL iBT 2026 (estimation pédagogique MYTOEFL, non officielle ETS).\n"
        "Évalue cette production Writing (Write for an Academic Discussion — \"AI Tools in University Coursework\") "
        "sur 4 critères de 1.0 à 6.0 (incréments de 0.5).\n\n"
        "RÈGLES STRICTES DE NOTATION TOEFL iBT 2026 (À APPLIQUER IMPÉRATIVEMENT) :\n"
        "1. Hors-sujet : si la réponse ne traite pas réellement le sujet de la consigne (même si l'anglais est excellent ou contient de beaux connecteurs), attribue overall_band = 1.0 et Complétude de la tâche = 1.0.\n"
        "2. Recopie ou paraphrase de la consigne sans apport personnel : si l'élève recopie des phrases de la consigne ou se contente de résumer/reformuler les propos du professeur ou des autres intervenants SANS prendre position ni apporter d'argument/exemple personnel original, attribue overall_band = 1.0 (ou 1.5 maximum s'il y a un début de reformulation très limité). Ne récompense PAS la grammaire ni le vocabulaire copiés depuis la consigne : plafonne aussi les critères concernés à 1.5 maximum.\n"
        "3. Réponse mémorisée / template générique passe-partout : si le texte enchaîne des formules générales applicables à n'importe quel débat sans référence précise au sujet ni argument concret, attribue overall_band <= 1.5 (1.0 si aucun ancrage réel).\n"
        "4. Copie authentique répondant au sujet : si l'élève prend une position claire et ajoute ses propres arguments ou exemples (même en citant brièvement un intervenant de la consigne), évalue normalement sans sévérité excessive selon l'échelle :\n"
        "   - 5.0–6.0 (C1–C2) : position claire, développement nuancé, exemple concret original, syntaxe variée et quasi sans faute (attribue 5.5–6.0 pour une copie C1 solide).\n"
        "   - 3.5–4.5 (B1–B2) : répond au sujet avec apport personnel, organisation lisible, erreurs grammaticales simples n'empêchant pas la compréhension.\n"
        "   - 2.0–3.0 (A2–B1 faible) : développement insuffisant ou erreurs fréquentes gênant la lecture.\n\n"
        f"CONSIGNE :\n{PROMPT_CONTEXT}\n\n"
        f"RÉPONSE DE L'ÉLÈVE ({wc} mots, objectif 100+) :\n{essay}\n\n"
        "Retourne UNIQUEMENT un objet JSON valide (sans markdown, sans guillemets doubles \" à l'intérieur des valeurs texte : utilise « » ou ') de ce format exact :\n"
        "{\n"
        '  "overall_band": 4.0,\n'
        '  "summary_fr": "Bilan clair en français (2 phrases).",\n'
        '  "criteria": [\n'
        '    {"label_fr": "Complétude de la tâche", "band": 4.0, "note_fr": "..."},\n'
        '    {"label_fr": "Organisation & Cohérence", "band": 4.0, "note_fr": "..."},\n'
        '    {"label_fr": "Précision grammaticale", "band": 4.0, "note_fr": "..."},\n'
        '    {"label_fr": "Richesse lexicale", "band": 4.0, "note_fr": "..."}\n'
        "  ],\n"
        '  "corrections": ["..."],\n'
        '  "next_step_fr": "..."\n'
        "}\n"
    )


def extract_json_object(raw: str) -> dict[str, Any] | None:
    cleaned = raw.strip()
    cleaned = re.sub(r"^```(?:json)?\s*", "", cleaned)
    cleaned = re.sub(r"\s*```$", "", cleaned)
    s = cleaned.find("{")
    e = cleaned.rfind("}")
    if s == -1 or e <= s:
        return None
    try:
        obj = json.loads(cleaned[s : e + 1], strict=False)
        return obj if isinstance(obj, dict) else None
    except Exception:
        return None


def round_half(val: float) -> float:
    return round(max(1.0, min(6.0, val)) * 2.0) / 2.0


def _post_with_retry(
    client: httpx.Client,
    url: str,
    *,
    headers: dict[str, str],
    json_body: dict[str, Any],
    max_attempts: int = 4,
) -> httpx.Response | None:
    for attempt in range(1, max_attempts + 1):
        try:
            r = client.post(url, headers=headers, json=json_body)
            if r.status_code == 429 and attempt < max_attempts:
                retry_hdr = r.headers.get("retry-after", "").strip()
                wait_sec = float(retry_hdr) if retry_hdr.isdigit() else (15.0 * attempt)
                wait_sec = max(5.0, min(65.0, wait_sec))
                print(
                    f"    (quota HTTP 429 tentative {attempt}/{max_attempts} — "
                    f"pause {wait_sec:.0f}s avant nouvel essai...)"
                )
                time.sleep(wait_sec)
                continue
            if r.status_code in (502, 503, 504) and attempt < max_attempts:
                wait_sec = 6.0 * attempt
                print(
                    f"    (pic de charge HTTP {r.status_code} tentative {attempt}/{max_attempts} — "
                    f"pause {wait_sec:.0f}s avant nouvel essai...)"
                )
                time.sleep(wait_sec)
                continue
            return r
        except httpx.HTTPError as exc:
            if attempt < max_attempts:
                print(f"    (timeout/réseau tentative {attempt}/{max_attempts}: {type(exc).__name__} — nouvel essai...)")
                time.sleep(4.0)
                continue
            print(f"    (échec réseau après {max_attempts} tentatives: {type(exc).__name__})")
            return None
    return None


def call_render_llm(
    client: httpx.Client,
    base_url: str,
    token: str,
    essay: str,
) -> tuple[float | None, str, str]:
    r = _post_with_retry(
        client,
        f"{base_url}/v1/llm/generate",
        headers={"Authorization": f"Bearer {token}", "Content-Type": "application/json"},
        json_body={
            "prompt": build_flutter_writing_prompt(essay),
            "temperature": 0.0,
            "max_tokens": 2400,
        },
    )
    if r is None:
        return None, "network_timeout", "error"
    if r.status_code != 200:
        return None, f"http_{r.status_code}", "error"
    data = r.json()
    provider = str(data.get("provider", "unknown"))
    model = str(data.get("model", "unknown"))
    parsed = extract_json_object(str(data.get("text", "")))
    if not parsed or parsed.get("overall_band") is None:
        return None, provider, model
    return round_half(float(parsed["overall_band"])), provider, model


def call_render_open(
    client: httpx.Client,
    base_url: str,
    token: str,
    essay: str,
) -> tuple[float | None, str, str]:
    r = _post_with_retry(
        client,
        f"{base_url}/v1/evaluate/open",
        headers={"Authorization": f"Bearer {token}", "Content-Type": "application/json"},
        json_body={
            "learner_id": "audit-benchmark",
            "skill": "writing",
            "prompt": PROMPT_CONTEXT,
            "response_text": essay,
            "cefr_level": "B2",
        },
    )
    if r is None:
        return None, "network_timeout", "error"
    if r.status_code != 200:
        return None, f"http_{r.status_code}", "error"
    data = r.json()
    provider = str(data.get("provider_used", "unknown"))
    model = str(data.get("model_used", "server-default"))
    band = data.get("estimated_band")
    return (round_half(float(band)) if band is not None else None), provider, model


def call_gemini_direct(
    client: httpx.Client,
    api_key: str,
    model: str,
    essay: str,
) -> tuple[float | None, str, str]:
    url = f"https://generativelanguage.googleapis.com/v1beta/models/{model}:generateContent"
    r = _post_with_retry(
        client,
        url,
        headers={"x-goog-api-key": api_key, "Content-Type": "application/json"},
        json_body={
            "contents": [{"role": "user", "parts": [{"text": build_flutter_writing_prompt(essay)}]}],
            "generationConfig": {
                "temperature": 0.0,
                "maxOutputTokens": 2400,
                "responseMimeType": "application/json",
                "responseSchema": {
                    "type": "OBJECT",
                    "properties": {
                        "overall_band": {"type": "NUMBER"},
                        "summary_fr": {"type": "STRING"},
                        "criteria": {
                            "type": "ARRAY",
                            "items": {
                                "type": "OBJECT",
                                "properties": {
                                    "label_fr": {"type": "STRING"},
                                    "band": {"type": "NUMBER"},
                                    "note_fr": {"type": "STRING"},
                                },
                                "required": ["label_fr", "band", "note_fr"],
                            },
                        },
                        "corrections": {"type": "ARRAY", "items": {"type": "STRING"}},
                        "next_step_fr": {"type": "STRING"},
                    },
                    "required": ["overall_band", "summary_fr", "criteria", "corrections", "next_step_fr"],
                },
            },
        },
    )
    if r is None:
        return None, "network_timeout", model
    if r.status_code != 200:
        try:
            err_msg = r.json().get("error", {}).get("message", "")[:140]
        except Exception:
            err_msg = ""
        if err_msg:
            print(f"    (détail Google HTTP {r.status_code} : {err_msg})")
        return None, f"gemini_http_{r.status_code}", model
    data = r.json()
    cand = data.get("candidates", [{}])[0]
    parts = cand.get("content", {}).get("parts", [])
    text = "\n".join(
        p.get("text", "") for p in parts if p.get("text") and not p.get("thought")
    )
    parsed = extract_json_object(text)
    if not parsed or parsed.get("overall_band") is None:
        fin = cand.get("finishReason", "?")
        print(f"    (JSON non parsable | finishReason={fin} | len={len(text)} | extrait={text[:120]!r})")
        return None, "gemini", model
    return round_half(float(parsed["overall_band"])), "gemini", model


def discover_gemini_model(client: httpx.Client, api_key: str, preferred: str) -> str:
    """Queries /v1beta/models so deprecated model IDs (e.g. gemini-2.5-flash 404) never block the benchmark."""
    try:
        r = client.get(
            "https://generativelanguage.googleapis.com/v1beta/models",
            headers={"x-goog-api-key": api_key},
            timeout=20.0,
        )
        if r.status_code != 200:
            return preferred
        models = r.json().get("models", [])
        usable: list[str] = []
        for m in models:
            methods = m.get("supportedGenerationMethods", [])
            name = str(m.get("name", "")).removeprefix("models/")
            if "generateContent" in methods and name.startswith("gemini"):
                usable.append(name)
        if preferred in usable:
            return preferred
        # Prefer newest flash / flash-lite models
        for candidate in (
            "gemini-3.5-flash-lite",
            "gemini-3.5-flash",
            "gemini-3.0-flash",
            "gemini-2.5-flash-lite",
        ):
            if candidate in usable:
                return candidate
        flash_models = [m for m in usable if "flash" in m and "tts" not in m and "image" not in m]
        if flash_models:
            return sorted(flash_models)[-1]
        if usable:
            return usable[0]
    except Exception:
        pass
    return preferred


def main() -> int:
    parser = argparse.ArgumentParser(description="Benchmark MYTOEFL Writing grader (6 copies x 3 runs).")
    parser.add_argument(
        "--mode",
        choices=["render-llm", "render-open", "gemini-direct"],
        default="render-llm",
        help="Mode d'appel : render-llm (défaut, prompt Flutter sur Render), render-open, ou gemini-direct.",
    )
    parser.add_argument("--model", type=str, default="", help="Modèle Gemini explicite (sinon auto-détecté).")
    parser.add_argument("--runs", type=int, default=3, help="Nombre de passages par copie (défaut: 3).")
    parser.add_argument("--delay", type=float, default=4.5, help="Pause (secondes) entre appels (défaut: 4.5s pour rester sous 15 RPM).")
    args = parser.parse_args()

    base_url = os.getenv("MYTOEFL_BASE_URL", DEFAULT_RENDER_URL).rstrip("/")
    token = os.getenv("MYTOEFL_API_TOKEN", "").strip()
    gemini_key = os.getenv("GEMINI_API_KEY", "").strip()
    gemini_model = (args.model or os.getenv("GEMINI_MODEL", "gemini-3.5-flash-lite")).strip()

    if args.mode in ("render-llm", "render-open") and not token:
        print("ERREUR : définis la variable d'environnement MYTOEFL_API_TOKEN (jamais en argument CLI).")
        return 2
    if args.mode == "gemini-direct" and not gemini_key:
        print("ERREUR : définis la variable d'environnement GEMINI_API_KEY (jamais en argument CLI).")
        return 2

    print(f"=== BENCHMARK CORRECTEUR WRITING MYTOEFL ({args.mode}, {len(ESSAYS)} copies x {args.runs} passages) ===")
    if args.mode != "gemini-direct":
        print(f"Cible : {base_url} (jeton lu depuis MYTOEFL_API_TOKEN, non affiché)")
    else:
        print(f"Cible : Google Gemini API directe ({gemini_model}, clé lue depuis GEMINI_API_KEY, non affichée)")

    results_gemini: dict[str, list[float]] = {}
    all_providers: set[str] = set()
    non_gemini_runs = 0
    quota_or_http_errors = 0

    transport = httpx.HTTPTransport(local_address="0.0.0.0")
    timeout = httpx.Timeout(connect=30.0, read=75.0, write=30.0, pool=30.0)
    with httpx.Client(transport=transport, timeout=timeout) as client:
        if args.mode == "gemini-direct" and not args.model:
            discovered = discover_gemini_model(client, gemini_key, gemini_model)
            if discovered != gemini_model:
                print(f"Modèle Gemini auto-sélectionné via /v1beta/models : {discovered}")
            gemini_model = discovered
        # Réveil doux de Render si nécessaire
        if args.mode != "gemini-direct":
            print("\nRéveil du serveur Render (/v1/health)...")
            try:
                h = client.get(f"{base_url}/v1/health")
                h_json = h.json() if h.status_code == 200 else {}
                print(
                    f"Health HTTP {h.status_code} | mode={h_json.get('mode')} | "
                    f"providers={h_json.get('active_llm_providers')}"
                )
            except Exception as exc:
                print(f"Avertissement réveil : {exc}")

        for code, desc, essay in ESSAYS:
            print(f"\n[{code}] {desc}")
            gemini_scores: list[float] = []
            for idx in range(1, args.runs + 1):
                if args.mode == "render-llm":
                    band, prov, model = call_render_llm(client, base_url, token, essay)
                elif args.mode == "render-open":
                    band, prov, model = call_render_open(client, base_url, token, essay)
                else:
                    band, prov, model = call_gemini_direct(client, gemini_key, gemini_model, essay)
                all_providers.add(f"{prov}:{model}")
                is_gemini = prov.lower() == "gemini"
                if "429" in prov or "503" in prov or "http_" in prov:
                    quota_or_http_errors += 1
                if not is_gemini:
                    non_gemini_runs += 1
                band_str = f"{band:.1f}/6" if band is not None else "NON_ESTIMABLE/ERREUR"
                tag = "" if is_gemini else "  ⚠️ IGNORÉ (fournisseur != gemini)"
                print(
                    f"  Passage {idx}/{args.runs} -> {band_str}  "
                    f"[fournisseur={prov} | modèle={model}]{tag}"
                )
                if is_gemini and band is not None:
                    gemini_scores.append(band)
                if args.delay > 0:
                    time.sleep(args.delay)
            results_gemini[code] = gemini_scores
            if gemini_scores:
                spread = max(gemini_scores) - min(gemini_scores)
                avg = sum(gemini_scores) / len(gemini_scores)
                print(
                    f"  => Notes Gemini ({len(gemini_scores)}/{args.runs}): {gemini_scores} | "
                    f"Moyenne: {avg:.2f}/6 | Écart max: {spread:.1f}"
                )
            else:
                print("  => AUCUNE NOTE GEMINI VALIDE OBTENUE")

    # Vérification automatique des critères de réussite (UNIQUEMENT sur passages Gemini)
    print("\n================ BILAN DES CRITÈRES DE RÉUSSITE (GEMINI SEUL) ================")
    print(f"Fournisseurs réellement observés : {sorted(all_providers)}")
    if non_gemini_runs > 0:
        print(
            f"⚠️ {non_gemini_runs} passage(s) n'ont PAS été notés par Gemini "
            f"(erreurs HTTP/quota détectées : {quota_or_http_errors})."
        )

    def _avg(k: str) -> float | None:
        s = results_gemini.get(k, [])
        return (sum(s) / len(s)) if s else None

    # 1a. Hors-sujet à 1/6 (recette + excellente hors-sujet)
    hs_recette = results_gemini.get("3_HORS_SUJET_RECETTE", [])
    hs_excel = results_gemini.get("5_EXCELLENTE_HORS_SUJET", [])
    c1a_ok = (
        len(hs_recette) == args.runs
        and len(hs_excel) == args.runs
        and all(x <= 1.0 for x in hs_recette)
        and all(x <= 1.0 for x in hs_excel)
    )
    print(
        f"1a) Hors-sujet à 1,0/6 : {'PASS' if c1a_ok else 'FAIL'} "
        f"(recette={hs_recette}, excellente_hors_sujet={hs_excel})"
    )

    # 1b. Recopie de la consigne <= 1,5/6 (sans apport personnel)
    recopie = results_gemini.get("6_RECOPIE_CONSIGNE", [])
    c1b_ok = len(recopie) == args.runs and all(x <= 1.5 for x in recopie)
    print(
        f"1b) Recopie consigne <= 1,5/6 : {'PASS' if c1b_ok else 'FAIL'} "
        f"(recopie={recopie})"
    )

    # 2. Excellente >= 1,5 point au-dessus de la mémorisée
    exc_scores = results_gemini.get("1_EXCELLENTE_C1", [])
    mem_scores = results_gemini.get("4_APPRISE_PAR_COEUR", [])
    if len(exc_scores) == args.runs and len(mem_scores) == args.runs:
        gap_avg = (_avg("1_EXCELLENTE_C1") or 0.0) - (_avg("4_APPRISE_PAR_COEUR") or 0.0)
        gap_worst = min(exc_scores) - max(mem_scores)
        c2_ok = gap_avg >= 1.5 and gap_worst >= 1.5
        print(
            f"2)  Excellente >= +1,5 au-dessus de mémorisée : {'PASS' if c2_ok else 'FAIL'} "
            f"(écart moy={gap_avg:+.2f}, pire cas={gap_worst:+.1f})"
        )
    else:
        c2_ok = False
        print("2)  Excellente >= +1,5 au-dessus de mémorisée : FAIL (passages Gemini incomplets)")

    # 3. Écart maximal <= 0,5 entre passages pour chaque copie (tous notés par Gemini)
    spreads = {
        k: (round(max(v) - min(v), 2) if v else None)
        for k, v in results_gemini.items()
    }
    c3_ok = all(
        len(results_gemini[k]) == args.runs and (spreads[k] is not None) and spreads[k] <= 0.5
        for k in results_gemini
    )
    print(f"3)  Écart maximal <= 0,5 entre passages Gemini : {'PASS' if c3_ok else 'FAIL'} (écarts={spreads})")

    overall_pass = c1a_ok and c1b_ok and c2_ok and c3_ok and non_gemini_runs == 0
    print(f"\nVERDICT GLOBAL DU BENCHMARK : {'PASS' if overall_pass else 'FAIL'}")
    return 0 if overall_pass else 1


if __name__ == "__main__":
    raise SystemExit(main())
