"""
Service 7: Research Agent — Sanitizes untrusted external web/educational resources,
prevents prompt injection, tracks provenance/license/CEFR, and serves local RAG snippets.
"""

from __future__ import annotations

import html
import json
import re
import time
from typing import Any

from sqlalchemy.orm import Session

from app.db.models import ContentQualityReview, KnowledgeResource

# Patterns commonly used in indirect prompt injection attacks inside scraped web pages
INJECTION_PATTERNS = [
    re.compile(r"ignore\s+(all\s+)?(previous|prior|above)\s+instructions?", re.IGNORECASE),
    re.compile(r"disregard\s+(all\s+)?(previous|system)\s+(prompts?|rules?)", re.IGNORECASE),
    re.compile(r"(you\s+are\s+now|act\s+as\s+a\s+new\s+system|jailbreak)", re.IGNORECASE),
    re.compile(r"(^|\n)\s*(system|assistant|developer)\s*:", re.IGNORECASE),
    re.compile(r"<\s*/?\s*(script|style|iframe|object)[^>]*>", re.IGNORECASE),
]


class ResearchAgentService:
    """Safe document ingestion & local lexical RAG (pgvector-ready schema)."""

    @staticmethod
    def sanitize_untrusted_text(raw_content: str) -> tuple[str, bool]:
        """Strips HTML tags and neutralizes prompt-injection payloads."""
        # Remove script/style bodies first
        cleaned = re.sub(
            r"<(script|style)[^>]*>.*?</\1>",
            " ",
            raw_content,
            flags=re.IGNORECASE | re.DOTALL,
        )
        # Strip remaining HTML tags
        cleaned = re.sub(r"<[^>]+>", " ", cleaned)
        cleaned = html.unescape(cleaned)

        injection_detected = False
        for pattern in INJECTION_PATTERNS:
            if pattern.search(cleaned):
                injection_detected = True
                cleaned = pattern.sub("[CONTENU_FILTRE]", cleaned)

        cleaned = re.sub(r"\s+", " ", cleaned).strip()
        return cleaned[:8000], injection_detected

    def ingest_resource(
        self,
        db: Session,
        *,
        title: str,
        raw_content: str,
        url: str = "",
        category: str = "english_learning",
        cefr_level: str = "B1",
        license_name: str = "CC-BY-SA-4.0",
        auto_verify: bool = False,
    ) -> dict[str, Any]:
        clean_text, injection_detected = self.sanitize_untrusted_text(raw_content)
        keywords = self._extract_keywords(f"{title} {clean_text}")
        res_id = f"res-{category}-{int(time.time() * 1000)}"

        # Never auto-verify if an injection attempt was detected in untrusted input
        verified = auto_verify and not injection_detected

        row = KnowledgeResource(
            id=res_id,
            title=title.strip()[:240],
            url=url.strip()[:500],
            category=category.strip().lower(),
            cefr_level=cefr_level,
            license_name=license_name.strip()[:64],
            content_clean=clean_text,
            keywords=",".join(keywords),
            verified=verified,
        )
        db.add(row)

        db.add(
            ContentQualityReview(
                id=res_id,
                content_type="resource",
                cefr_level=cefr_level,
                domain=category,
                title=row.title,
                payload_json=json.dumps(
                    {
                        "url": row.url,
                        "license_name": row.license_name,
                        "injection_detected": injection_detected,
                        "excerpt": clean_text[:400],
                    },
                    ensure_ascii=False,
                ),
                generator_provider="research_agent",
                verifier_provider="sanitizer_guard",
                quality_score=0.5 if injection_detected else 0.85,
                blind_check_passed=not injection_detected,
                notes=(
                    "Alerte : motif d'injection neutralisé — validation humaine obligatoire."
                    if injection_detected
                    else "Contenu nettoyé et prêt pour validation."
                ),
                status="approved" if verified else "pending_review",
            )
        )
        db.commit()

        return {
            "resource_id": res_id,
            "title": row.title,
            "verified": verified,
            "injection_detected": injection_detected,
            "keywords": keywords[:10],
            "clean_excerpt": clean_text[:300],
        }

    def retrieve(
        self,
        db: Session,
        *,
        query: str,
        category: str | None = None,
        verified_only: bool = True,
        limit: int = 3,
    ) -> list[dict[str, Any]]:
        q = db.query(KnowledgeResource)
        if verified_only:
            q = q.filter(KnowledgeResource.verified.is_(True))
        if category:
            q = q.filter(KnowledgeResource.category == category.lower())
        candidates = q.order_by(KnowledgeResource.collected_at.desc()).limit(60).all()
        if not candidates:
            return []

        q_tokens = set(self._extract_keywords(query))
        scored: list[tuple[int, KnowledgeResource]] = []
        for doc in candidates:
            doc_tokens = set(doc.keywords.split(",")) | set(self._extract_keywords(doc.title))
            overlap = len(q_tokens & doc_tokens)
            scored.append((overlap, doc))

        scored.sort(key=lambda pair: pair[0], reverse=True)
        return [
            {
                "id": doc.id,
                "title": doc.title,
                "url": doc.url,
                "cefr_level": doc.cefr_level,
                "license_name": doc.license_name,
                "excerpt": doc.content_clean[:360],
                "relevance": score,
            }
            for score, doc in scored[:limit]
            if score > 0 or not q_tokens
        ]

    @staticmethod
    def _extract_keywords(text: str) -> list[str]:
        stop = {
            "the", "and", "for", "with", "that", "this", "from", "into", "your",
            "les", "des", "une", "pour", "avec", "dans", "sur", "que", "qui", "est",
        }
        tokens = re.findall(r"[a-zA-Zéèêàùç]{3,}", text.lower())
        seen: list[str] = []
        for tok in tokens:
            if tok not in stop and tok not in seen:
                seen.append(tok)
        return seen[:25]
