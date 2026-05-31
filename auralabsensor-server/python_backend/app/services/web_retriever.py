from __future__ import annotations

import re
from typing import Any
from urllib.parse import quote_plus, urlparse

import httpx
from bs4 import BeautifulSoup

from app.api.schemas import RetrievedChunk
from app.config import get_settings
from app.services.normalize_service import load_registry
from app.services.retrieval_cache import cache_get, cache_key, cache_set

ALLOWED_DOMAINS = (
    "raspberrypi.com",
    "raspberrypi.org",
    "pinout.xyz",
    "electronics.stackexchange.com",
    "stackoverflow.com",
    "adafruit.com",
    "sparkfun.com",
    "wikipedia.org",
    "github.com",
    "datasheet",
)

_session_cache: dict[str, list[RetrievedChunk]] = {}

# Simple in-process cache for free-text web searches (query -> formatted text).
_web_search_cache: dict[str, str] = {}


def _domain_allowed(url: str) -> bool:
    host = urlparse(url).netloc.lower()
    return any(d in host or d in url.lower() for d in ALLOWED_DOMAINS)


def _fetch_snippets(query: str, max_results: int = 3) -> list[tuple[str, str]]:
    """Lightweight DuckDuckGo HTML search for allowlisted domains."""
    url = f"https://html.duckduckgo.com/html/?q={quote_plus(query)}"
    snippets: list[tuple[str, str]] = []
    try:
        with httpx.Client(timeout=8.0, follow_redirects=True) as client:
            resp = client.get(url, headers={"User-Agent": "AuraLab/1.0"})
            resp.raise_for_status()
            soup = BeautifulSoup(resp.text, "lxml")
            for result in soup.select(".result")[:12]:
                link = result.select_one("a.result__a")
                snippet_el = result.select_one(".result__snippet")
                if not link or not snippet_el:
                    continue
                href = link.get("href", "")
                if not _domain_allowed(href):
                    continue
                text = f"{link.get_text(strip=True)}: {snippet_el.get_text(strip=True)}"
                snippets.append((href, text))
                if len(snippets) >= max_results:
                    break
    except Exception:
        pass
    return snippets


def web_search(query: str, max_results: int = 4) -> str:
    """Free-text web search over reputable, allowlisted domains.

    Returns a compact, human-readable block of result snippets (with source URLs)
    for the LLM to read, or a short "no results" message. Designed to back a
    LangChain tool, so it never raises — failures degrade to an empty result.
    """
    query = (query or "").strip()
    if not query:
        return "No search query provided."

    cached = _web_search_cache.get(query)
    if cached is not None:
        return cached

    # Bias generic questions toward Raspberry Pi context.
    search_q = query if "raspberry" in query.lower() else f"Raspberry Pi {query}"
    snippets = _fetch_snippets(search_q, max_results=max_results)

    if not snippets:
        result = "No relevant web results were found for this query."
    else:
        lines = [f"{i}. {text}\n   Source: {href}" for i, (href, text) in enumerate(snippets, 1)]
        result = "\n".join(lines)

    _web_search_cache[query] = result
    return result


def retrieve_web_chunks(
    query: str,
    component_id: str,
    board_model: str,
    k: int = 3,
) -> list[RetrievedChunk]:
    settings = get_settings()
    if not settings.enable_web_retrieval:
        return []

    cache_k = cache_key(component_id, board_model, "web")
    cached = cache_get(cache_k)
    if cached is not None:
        return cached

    session_key = f"{component_id}|{board_model}"
    if session_key in _session_cache:
        return _session_cache[session_key]

    registry = load_registry()
    entry = registry.get(component_id, {})
    terms = " ".join(entry.get("manual_search_terms", [])[:3])
    search_q = f"{component_id} {terms} Raspberry Pi {board_model.replace('_', ' ')}"

    chunks: list[RetrievedChunk] = []
    for i, (href, text) in enumerate(_fetch_snippets(search_q, max_results=k)):
        chunks.append(
            RetrievedChunk(
                text=text[:2000],
                metadata={
                    "url": href,
                    "source_type": "web",
                    "component_id": component_id,
                    "board_model": board_model,
                },
                score=0.7 - i * 0.05,
                source_tier=2,
            )
        )

    _session_cache[session_key] = chunks
    cache_set(cache_k, chunks)
    return chunks
