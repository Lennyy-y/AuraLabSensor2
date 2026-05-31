import json
import re
from functools import lru_cache
from pathlib import Path
from typing import Any

from rapidfuzz import fuzz

from app.config import get_settings

_REGISTRY: dict[str, Any] | None = None


@lru_cache
def load_registry(path: str | None = None) -> dict[str, Any]:
    registry_path = Path(path) if path else get_settings().registry_path
    with registry_path.open(encoding="utf-8") as f:
        return json.load(f)


def _normalize_key(raw: str) -> str:
    return re.sub(r"[\s\-]+", "_", raw.strip()).upper()


def canonicalize_component_id(raw: str, registry: dict[str, Any] | None = None) -> str | None:
    reg = registry or load_registry()
    key = _normalize_key(raw)
    if key in reg:
        return key
    for canonical, entry in reg.items():
        if key == _normalize_key(canonical):
            return canonical
        for alias in entry.get("aliases", []):
            if key == _normalize_key(alias) or raw.strip().lower() == alias.lower():
                return canonical
        if raw.strip().upper() == canonical:
            return canonical
    return None


def normalize_transcript(raw: str, registry: dict[str, Any] | None = None) -> str:
    reg = registry or load_registry()
    text = raw
    replacements = [
        (r"\bUSB\s+deep\b", "USB DP"),
        (r"\beye\s+squared\s+C\b", "I2C", re.IGNORECASE),
        (r"\bG\s+P\s+I\s+O\b", "GPIO"),
        (r"\bI\s+squared\s+C\b", "I2C"),
        (r"\bI\s+two\s+C\b", "I2C"),
    ]
    for item in replacements:
        pattern = item[0]
        repl = item[1]
        flags = item[2] if len(item) > 2 else 0
        text = re.sub(pattern, repl, text, flags=flags)

    for canonical, entry in reg.items():
        for alias in entry.get("aliases", []):
            if len(alias) >= 3 and alias.lower() in text.lower():
                text = re.sub(re.escape(alias), canonical.replace("_", " "), text, flags=re.IGNORECASE)
        if fuzz.partial_ratio(canonical.lower().replace("_", " "), text.lower()) >= 90:
            text = re.sub(
                re.escape(canonical.replace("_", " ")),
                canonical.replace("_", " "),
                text,
                flags=re.IGNORECASE,
            )

    for canonical, entry in reg.items():
        for term in entry.get("manual_search_terms", [])[:2]:
            words = term.split()[:3]
            phrase = " ".join(words)
            if len(phrase) > 4 and fuzz.ratio(phrase.lower(), text.lower()) >= 85:
                if canonical.replace("_", " ") not in text:
                    text = f"{text} {canonical.replace('_', ' ')}"

    return text.strip()


def build_retrieval_query(transcript: str, component_id: str, board_model: str) -> str:
    reg = load_registry()
    entry = reg.get(component_id, {})
    terms = " ".join(entry.get("manual_search_terms", [])[:3])
    board_label = board_model.replace("_", " ")
    return (
        f"{component_id} purpose function signaling {terms} {board_label} {transcript}"
    ).strip()
