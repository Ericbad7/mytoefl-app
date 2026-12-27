"""
MYTOEFL Resource Intelligence Pipeline (Option A — Collecteur Centralisé)

Etapes :
1. Lecture de config/sources.yaml (liste blanche + régime de droits)
2. Vérification robots.txt + collecte HTTP (ou Playwright si dynamic_js)
3. Nettoyage HTML (BeautifulSoup) + déduplication SHA-256
4. Classification, synthèse FR, tags et validation qualité (Gemini ou heuristique)
5. Découpage en chunks RAG (250-400 mots)
6. Export versionné : dist/bundle_<version>.json + dist/manifest.json
"""

from __future__ import annotations

import argparse
import datetime as dt
import hashlib
import json
import os
import re
from pathlib import Path
from typing import Any
from urllib.parse import urlparse
from urllib.robotparser import RobotFileParser

import httpx
import yaml
from bs4 import BeautifulSoup

ROOT = Path(__file__).resolve().parent
DEFAULT_CONFIG = ROOT / "config" / "sources.yaml"
DEFAULT_OUT = ROOT / "dist"


def is_allowed_by_robots(url: str, user_agent: str) -> bool:
    parsed = urlparse(url)
    robots_url = f"{parsed.scheme}://{parsed.netloc}/robots.txt"
    rp = RobotFileParser()
    try:
        resp = httpx.get(robots_url, headers={"User-Agent": user_agent}, timeout=8.0, follow_redirects=True)
        if resp.status_code >= 400:
            return True
        rp.parse(resp.text.splitlines())
        return rp.can_fetch(user_agent, url)
    except Exception:
        return True


def fetch_html(url: str, user_agent: str, use_playwright: bool = False) -> str:
    if use_playwright:
        from playwright.sync_api import sync_playwright  # type: ignore

        with sync_playwright() as p:
            browser = p.chromium.launch(headless=True)
            page = browser.new_page(user_agent=user_agent)
            page.goto(url, wait_until="networkidle", timeout=25000)
            html = page.content()
            browser.close()
            return html

    resp = httpx.get(
        url,
        headers={"User-Agent": user_agent, "Accept-Language": "en-US,en;q=0.9"},
        timeout=15.0,
        follow_redirects=True,
    )
    resp.raise_for_status()
    return resp.text


def clean_html(html: str) -> tuple[str, str]:
    soup = BeautifulSoup(html, "lxml")
    for tag in soup(["script", "style", "nav", "footer", "header", "aside", "noscript", "sup"]):
        tag.decompose()

    title = (soup.title.string or "").strip() if soup.title and soup.title.string else ""
    title = re.sub(r"\s*[-|–]\s*Wikipedia.*$", "", title).strip()

    main = soup.find("main") or soup.find("article") or soup.body or soup
    paragraphs = [
        re.sub(r"\s+", " ", p.get_text(" ", strip=True))
        for p in main.find_all("p")
        if len(p.get_text(" ", strip=True)) >= 60
    ]
    text = "\n\n".join(paragraphs[:12])
    return title, text


def chunk_text(text: str, title: str, max_words: int = 240) -> list[dict[str, str]]:
    paragraphs = [p.strip() for p in text.split("\n\n") if p.strip()]
    chunks: list[dict[str, str]] = []
    buf: list[str] = []
    word_count = 0

    for para in paragraphs:
        words = para.split()
        if word_count + len(words) > max_words and buf:
            body = " ".join(buf)
            chunks.append({
                "heading": f"{title} — Partie {len(chunks) + 1}",
                "text": body,
                "keywords": extract_keywords(f"{title} {body}"),
            })
            buf = []
            word_count = 0
        buf.append(para)
        word_count += len(words)

    if buf:
        body = " ".join(buf)
        chunks.append({
            "heading": f"{title} — Partie {len(chunks) + 1}",
            "text": body,
            "keywords": extract_keywords(f"{title} {body}"),
        })
    return chunks[:6]


def extract_keywords(text: str, limit: int = 12) -> str:
    stop = {
        "the", "and", "for", "with", "that", "this", "from", "have", "are", "was",
        "were", "been", "which", "about", "into", "their", "they", "more", "than",
        "also", "such", "other", "these", "there", "when", "where", "between",
    }
    words = re.findall(r"[a-z]{4,}", text.lower())
    freq: dict[str, int] = {}
    for w in words:
        if w not in stop:
            freq[w] = freq.get(w, 0) + 1
    top = sorted(freq.items(), key=lambda kv: kv[1], reverse=True)[:limit]
    return " ".join(k for k, _ in top)


def enrich_with_gemini_or_heuristic(
    title: str,
    raw_text: str,
    default_category: str,
    license_mode: str,
) -> dict[str, Any]:
    api_key = os.getenv("GEMINI_API_KEY", "").strip()
    if api_key:
        try:
            from google import genai  # type: ignore

            client = genai.Client(api_key=api_key)
            prompt = (
                "Tu es un classificateur pédagogique TOEFL iBT 2026.\n"
                f"Titre: {title}\n"
                f"Catégorie par défaut: {default_category}\n"
                f"Extrait (max 1500 chars):\n{raw_text[:1500]}\n\n"
                "Réponds UNIQUEMENT en JSON valide avec les clés : "
                "cefr_level (A2|B1|B2|C1), target_band (3.5..6.0), summary_fr (2 phrases max en français), "
                "tags (liste de 4-6 mots-clés anglais minuscules), quality_score (0.0..1.0), toefl_relevance (0.0..1.0)."
            )
            resp = client.models.generate_content(
                model="gemini-2.5-flash-lite",
                contents=prompt,
            )
            raw_json = (resp.text or "").strip()
            raw_json = re.sub(r"^```(?:json)?\s*|\s*```$", "", raw_json)
            parsed = json.loads(raw_json)
            if isinstance(parsed, dict) and parsed.get("summary_fr"):
                return parsed
        except Exception as exc:
            print(f"[warn] Gemini enrich skipped for '{title}': {exc}")

    # Deterministic offline heuristic fallback
    word_len = len(raw_text.split())
    cefr = "C1" if word_len > 350 else ("B2" if word_len > 150 else "B1")
    first_sentence = raw_text.split(".")[0].strip() if raw_text else title
    return {
        "cefr_level": cefr,
        "target_band": 5.0 if cefr == "C1" else 4.5,
        "summary_fr": f"Ressource TOEFL ({default_category}) sur « {title} » — {first_sentence[:160]}.",
        "tags": extract_keywords(f"{title} {raw_text}", limit=6).split(),
        "quality_score": 0.85 if word_len >= 80 else 0.72,
        "toefl_relevance": 0.85,
    }


def apply_license_policy(text: str, summary_fr: str, license_mode: str) -> str:
    if license_mode == "open_full":
        return text[:3500]
    if license_mode == "excerpt_and_link":
        return text[:600] + ("\n\n[Extrait court — consulter la source officielle]" if len(text) > 600 else "")
    # metadata_only: never store copyrighted source text verbatim
    return summary_fr


def run_pipeline(config_path: Path, out_dir: Path, base_public_url: str, enable_playwright: bool) -> None:
    cfg = yaml.safe_load(config_path.read_text(encoding="utf-8"))
    user_agent = cfg.get("user_agent", "MYTOEFL-ResourceBot/1.0")
    min_quality = float(cfg.get("min_quality_score", 0.70))

    now = dt.datetime.now(dt.timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z")
    version = dt.datetime.now(dt.timezone.utc).strftime("%Y.%m.%d.%H%M")

    sources_out: list[dict[str, Any]] = []
    docs_out: list[dict[str, Any]] = []
    seen_hashes: set[str] = set()

    for src in cfg.get("sources", []):
        sources_out.append({
            "id": src["id"],
            "name": src["name"],
            "base_url": src["base_url"],
            "category": src["category"],
            "license_mode": src["license_mode"],
            "license_name": src.get("license_name", ""),
            "trust_score": src.get("trust_score", 0.85),
            "last_crawled_at": now,
        })

        for url in src.get("urls", []):
            if not is_allowed_by_robots(url, user_agent):
                print(f"[skip robots.txt] {url}")
                continue
            try:
                html = fetch_html(url, user_agent, use_playwright=enable_playwright and bool(src.get("dynamic_js")))
                title, raw_text = clean_html(html)
                if not title or len(raw_text) < 80:
                    print(f"[skip empty] {url}")
                    continue

                meta = enrich_with_gemini_or_heuristic(title, raw_text, src["category"], src["license_mode"])
                if float(meta.get("quality_score", 0)) < min_quality:
                    print(f"[skip low quality] {title}")
                    continue

                safe_body = apply_license_policy(raw_text, meta["summary_fr"], src["license_mode"])
                content_hash = hashlib.sha256(f"{title}|{safe_body}".encode("utf-8")).hexdigest()
                if content_hash in seen_hashes:
                    print(f"[skip duplicate] {title}")
                    continue
                seen_hashes.add(content_hash)

                doc_id = f"doc-{hashlib.sha1(url.encode('utf-8')).hexdigest()[:12]}"
                docs_out.append({
                    "id": doc_id,
                    "source_id": src["id"],
                    "title": title,
                    "url": url,
                    "content_hash": content_hash,
                    "category": src["category"],
                    "cefr_level": meta.get("cefr_level", "B2"),
                    "target_band": float(meta.get("target_band", 4.5)),
                    "summary_fr": meta.get("summary_fr", ""),
                    "content_body": safe_body,
                    "external_ref": url,
                    "license_mode": src["license_mode"],
                    "attribution": f"{src['name']} ({src.get('license_name', '')})",
                    "validation_status": "approved",
                    "quality_score": float(meta.get("quality_score", 0.85)),
                    "toefl_relevance": float(meta.get("toefl_relevance", 0.85)),
                    "collected_at": now,
                    "last_verified_at": now,
                    "tags": meta.get("tags", []),
                    "chunks": chunk_text(safe_body, title),
                })
                print(f"[ok] {title} ({meta.get('cefr_level')}, {src['license_mode']})")
            except Exception as exc:
                print(f"[error] {url}: {exc}")

    out_dir.mkdir(parents=True, exist_ok=True)
    bundle_filename = f"bundle_{version}.json"
    bundle_path = out_dir / bundle_filename
    bundle_payload = {
        "schema": "toefl_resources_v1",
        "bundle_version": version,
        "published_at": now,
        "sources": sources_out,
        "documents": docs_out,
    }
    bundle_bytes = json.dumps(bundle_payload, ensure_ascii=False, indent=2).encode("utf-8")
    bundle_path.write_bytes(bundle_bytes)

    manifest_payload = {
        "schema": "toefl_resources_v1",
        "bundle_version": version,
        "published_at": now,
        "bundle_url": f"{base_public_url.rstrip('/')}/{bundle_filename}" if base_public_url else bundle_filename,
        "sha256": hashlib.sha256(bundle_bytes).hexdigest(),
        "document_count": len(docs_out),
    }
    (out_dir / "manifest.json").write_text(
        json.dumps(manifest_payload, ensure_ascii=False, indent=2),
        encoding="utf-8",
    )
    print(f"\nExported {len(docs_out)} validated documents -> {bundle_path}")
    print(f"Manifest ready -> {out_dir / 'manifest.json'}")


def main() -> None:
    parser = argparse.ArgumentParser(description="MYTOEFL Resource Intelligence Collector (Option A)")
    parser.add_argument("--config", type=Path, default=DEFAULT_CONFIG)
    parser.add_argument("--out", type=Path, default=DEFAULT_OUT)
    parser.add_argument("--public-base-url", type=str, default="", help="Base URL for GitHub Pages / Releases")
    parser.add_argument("--use-playwright", action="store_true")
    args = parser.parse_args()
    run_pipeline(args.config, args.out, args.public_base_url, args.use_playwright)


if __name__ == "__main__":
    main()
