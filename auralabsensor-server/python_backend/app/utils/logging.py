import json
import logging
import sys
from typing import Any

from app.config import get_settings


def setup_logging() -> None:
    settings = get_settings()
    logging.basicConfig(
        level=getattr(logging, settings.log_level.upper(), logging.INFO),
        stream=sys.stdout,
        format="%(message)s",
    )


def log_structured(event: str, **fields: Any) -> None:
    payload = {"event": event, **fields}
    logging.getLogger("auralab").info(json.dumps(payload, default=str))
