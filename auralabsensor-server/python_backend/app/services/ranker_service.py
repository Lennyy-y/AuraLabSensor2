from app.api.schemas import RetrievedChunk


def rank_chunks(chunks: list[RetrievedChunk], max_chunks: int = 8) -> list[RetrievedChunk]:
    if not chunks:
        return []

    tier1 = [c for c in chunks if c.source_tier == 1]
    other = [c for c in chunks if c.source_tier != 1]

    tier1.sort(key=lambda c: c.score, reverse=True)
    other.sort(key=lambda c: (c.source_tier, -c.score))

    ranked = tier1 + other
    result: list[RetrievedChunk] = []
    seen_text: set[str] = set()

    for chunk in ranked:
        key = chunk.text[:200]
        if key in seen_text:
            continue
        seen_text.add(key)
        result.append(chunk)
        if len(result) >= max_chunks:
            break

    if tier1 and not any(c.source_tier == 1 for c in result):
        result = tier1[: max(1, max_chunks - len(other))] + result[: max_chunks - 1]

    return result[:max_chunks]
