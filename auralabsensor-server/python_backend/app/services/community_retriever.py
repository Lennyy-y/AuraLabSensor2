from __future__ import annotations

from app.api.schemas import RetrievedChunk
from app.config import get_settings
from app.services.retrieval_cache import cache_get, cache_key, cache_set

# Curated-style stubs for POC when live forum APIs are unavailable.
_COMMUNITY_STUBS: dict[str, list[str]] = {
    "USB_DP": [
        "Forum tip: Use a short USB trace and solid ground return for high-speed USB on Pi boards.",
        "Practitioner note: If USB devices drop, check cable quality before suspecting the D+ line.",
    ],
    "GPIO17": [
        "Community tip: Add a series resistor when driving LEDs from GPIO17 to limit current.",
        "Reddit r/raspberry_pi: Remember to set pin mode before read/write in your script.",
    ],
    "SDA1": [
        "StackExchange-style tip: Pull-up resistors on SDA are usually required for I2C devices.",
    ],
    "5V_PWR": [
        "Forum advice: Prefer the official PSU; USB hubs may not supply enough current for peripherals.",
    ],
    "GND": [
        "Practitioner tip: Star grounding sensitive analog circuits; Pi has multiple GND pins tied internally.",
    ],
}


def _dedupe_chunks(chunks: list[RetrievedChunk], threshold: float = 0.92) -> list[RetrievedChunk]:
    kept: list[RetrievedChunk] = []
    for chunk in chunks:
        duplicate = False
        for other in kept:
            a = set(chunk.text.lower().split())
            b = set(other.text.lower().split())
            if not a or not b:
                continue
            overlap = len(a & b) / max(len(a), len(b))
            if overlap >= threshold:
                duplicate = True
                break
        if not duplicate:
            kept.append(chunk)
    return kept


def retrieve_community_chunks(
    query: str,
    component_id: str,
    board_model: str,
    k: int = 3,
) -> list[RetrievedChunk]:
    settings = get_settings()
    if not settings.enable_community_retrieval:
        return []

    cache_k = cache_key(component_id, board_model, "community")
    cached = cache_get(cache_k)
    if cached is not None:
        return cached

    texts = _COMMUNITY_STUBS.get(component_id, [])
    chunks = [
        RetrievedChunk(
            text=t,
            metadata={
                "source_type": "community",
                "component_id": component_id,
                "board_model": board_model,
                "score": 5,
            },
            score=0.55,
            source_tier=3,
        )
        for t in texts[:k]
    ]
    chunks = _dedupe_chunks(chunks)
    cache_set(cache_k, chunks)
    return chunks
