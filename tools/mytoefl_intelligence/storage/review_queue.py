"""
File de validation humaine (Autonome avec validation).
Tout contenu généré est d'abord stocké en `pending_review` dans staging/review_queue.json
et ne passe en production qu'après validation explicite.
"""

from __future__ import annotations

import datetime as dt
import json
from pathlib import Path

from schemas.models import ReviewQueueItem

DEFAULT_QUEUE_FILE = Path(__file__).resolve().parent.parent / "staging" / "review_queue.json"


class ReviewQueueStore:
    def __init__(self, path: Path = DEFAULT_QUEUE_FILE) -> None:
        self.path = path

    def load_all(self) -> list[ReviewQueueItem]:
        if not self.path.exists():
            return []
        raw = json.loads(self.path.read_text(encoding="utf-8"))
        return [ReviewQueueItem.model_validate(item) for item in raw]

    def save_all(self, items: list[ReviewQueueItem]) -> None:
        self.path.parent.mkdir(parents=True, exist_ok=True)
        payload = [i.model_dump() for i in items]
        self.path.write_text(json.dumps(payload, ensure_ascii=False, indent=2), encoding="utf-8")

    def stage_item(self, item: ReviewQueueItem) -> None:
        items = [i for i in self.load_all() if i.id != item.id]
        items.append(item)
        self.save_all(items)

    def set_status(self, item_id: str, status: str) -> bool:
        now = dt.datetime.now(dt.timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z")
        items = self.load_all()
        updated = False
        for idx, item in enumerate(items):
            if item.id == item_id:
                items[idx] = item.model_copy(update={"status": status, "reviewed_at": now})
                updated = True
                break
        if updated:
            self.save_all(items)
        return updated

    def summary(self) -> dict[str, int]:
        items = self.load_all()
        return {
            "total": len(items),
            "pending_review": sum(1 for i in items if i.status == "pending_review"),
            "approved": sum(1 for i in items if i.status == "approved"),
            "rejected": sum(1 for i in items if i.status == "rejected"),
        }
