"""
MYTOEFL Resource Intelligence — Option B Micro-API (FastAPI)

Déclenchée ponctuellement par MYTOEFL uniquement quand une notion manque
dans la base SQLite locale. Respecte une liste blanche stricte (anti-SSRF).
"""

from __future__ import annotations

import datetime as dt
import hashlib
import ipaddress
import socket
from pathlib import Path
from typing import Any
from urllib.parse import quote, urlparse

import httpx
import yaml
from fastapi import FastAPI, HTTPException
from pydantic import BaseModel, Field

from pipeline import (
    apply_license_policy,
    chunk_text,
    clean_html,
    enrich_with_gemini_or_heuristic,
    fetch_html,
    is_allowed_by_robots,
)

ROOT = Path(__file__).resolve().parent
CONFIG_PATH = ROOT / "config" / "sources.yaml"

app = FastAPI(title="MYTOEFL Resource Intelligence API", version="1.0.0")


class LookupRequest(BaseModel):
    query: str = Field(..., min_length=3, max_length=200)
    cefr_level: str = Field(default="B2")
    url: str | None = Field(default=None, description="Optional allowlisted URL")


def _load_allowlist() -> set[str]:
    cfg = yaml.safe_load(CONFIG_PATH.read_text(encoding="utf-8"))
    hosts: set[str] = set()
    for src in cfg.get("sources", []):
        host = urlparse(src.get("base_url", "")).hostname
        if host:
            hosts.add(host.lower())
    return hosts


def _is_safe_public_url(url: str, allowlist: set[str]) -> bool:
    parsed = urlparse(url)
    if parsed.scheme != "https" or not parsed.hostname:
        return False
    host = parsed.hostname.lower()
    if not any(host == allowed or host.endswith(f".{allowed}") for allowed in allowlist):
        return False
    try:
        ip = ipaddress.ip_address(socket.gethostbyname(host))
        if ip.is_private or ip.is_loopback or ip.is_link_local or ip.is_reserved:
            return False
    except Exception:
        return False
    return True


@app.get("/health")
def health() -> dict[str, str]:
    return {"status": "ok"}


@app.post("/v1/lookup")
def lookup_topic(req: LookupRequest) -> dict[str, Any]:
    allowlist = _load_allowlist()
    user_agent = "MYTOEFL-ResourceBot/1.0 (+educational-noncommercial)"
    now = dt.datetime.now(dt.timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z")

    target_url = req.url
    if target_url:
        if not _is_safe_public_url(target_url, allowlist):
            raise HTTPException(status_code=403, detail="URL not in authorized allowlist.")
    else:
        # Safe CC-BY-SA Wikipedia open search fallback for academic reading topics
        search_url = f"https://en.wikipedia.org/w/api.php?action=opensearch&search={quote(req.query)}&limit=1&format=json"
        try:
            r = httpx.get(search_url, headers={"User-Agent": user_agent}, timeout=8.0)
            data = r.json()
            urls = data[3] if isinstance(data, list) and len(data) >= 4 else []
            if not urls:
                return {"schema": "toefl_resources_v1", "bundle_version": now, "sources": [], "documents": []}
            target_url = urls[0]
        except Exception as exc:
            raise HTTPException(status_code=502, detail=f"Search failed: {exc}") from exc

    if not target_url or not _is_safe_public_url(target_url, allowlist):
        return {"schema": "toefl_resources_v1", "bundle_version": now, "sources": [], "documents": []}
    if not is_allowed_by_robots(target_url, user_agent):
        raise HTTPException(status_code=403, detail="Blocked by robots.txt")

    html = fetch_html(target_url, user_agent)
    title, raw_text = clean_html(html)
    if not title or len(raw_text) < 80:
        return {"schema": "toefl_resources_v1", "bundle_version": now, "sources": [], "documents": []}

    license_mode = "open_full" if "wikipedia.org" in target_url else "excerpt_and_link"
    meta = enrich_with_gemini_or_heuristic(title, raw_text, "reading", license_mode)
    safe_body = apply_license_policy(raw_text, meta["summary_fr"], license_mode)
    doc_id = f"doc-ondemand-{hashlib.sha1(target_url.encode('utf-8')).hexdigest()[:10]}"

    return {
        "schema": "toefl_resources_v1",
        "bundle_version": f"ondemand-{now}",
        "published_at": now,
        "sources": [
            {
                "id": "src-ondemand-web",
                "name": "Recherche ponctuelle autorisée (Option B)",
                "base_url": f"https://{urlparse(target_url).hostname}",
                "category": "reading",
                "license_mode": license_mode,
                "license_name": "CC-BY-SA-4.0 / Extrait autorisé",
                "trust_score": 0.88,
                "last_crawled_at": now,
            }
        ],
        "documents": [
            {
                "id": doc_id,
                "source_id": "src-ondemand-web",
                "title": title,
                "url": target_url,
                "content_hash": hashlib.sha256(f"{title}|{safe_body}".encode("utf-8")).hexdigest(),
                "category": "reading",
                "cefr_level": meta.get("cefr_level", req.cefr_level),
                "target_band": float(meta.get("target_band", 4.5)),
                "summary_fr": meta.get("summary_fr", ""),
                "content_body": safe_body,
                "external_ref": target_url,
                "license_mode": license_mode,
                "attribution": f"Collecte ponctuelle autorisée ({urlparse(target_url).hostname})",
                "validation_status": "approved",
                "quality_score": float(meta.get("quality_score", 0.82)),
                "toefl_relevance": float(meta.get("toefl_relevance", 0.85)),
                "collected_at": now,
                "last_verified_at": now,
                "tags": meta.get("tags", []),
                "chunks": chunk_text(safe_body, title),
            }
        ],
    }
