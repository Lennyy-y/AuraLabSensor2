from typing import Any

from langchain_chroma import Chroma
from langchain_community.embeddings import HuggingFaceEmbeddings

from app.api.schemas import RetrievedChunk
from app.config import get_settings
from app.services.normalize_service import load_registry
from app.services.retrieval_cache import cache_get, cache_key, cache_set
from app.utils.logging import log_structured

EMBEDDING_MODEL = "sentence-transformers/all-MiniLM-L6-v2"
COLLECTION = "auralab_manuals"


def _get_vectorstore() -> Chroma:
    settings = get_settings()
    embeddings = HuggingFaceEmbeddings(model_name=EMBEDDING_MODEL)
    return Chroma(
        collection_name=COLLECTION,
        embedding_function=embeddings,
        persist_directory=str(settings.chroma_path),
    )


def _search(
    store: Chroma,
    query: str,
    where: dict[str, Any] | None,
    k: int,
) -> list[RetrievedChunk]:
    try:
        if where:
            results = store.similarity_search_with_score(query, k=k, filter=where)
        else:
            results = store.similarity_search_with_score(query, k=k)
    except Exception:
        results = store.similarity_search_with_score(query, k=k)

    chunks: list[RetrievedChunk] = []
    for doc, distance in results:
        score = 1.0 / (1.0 + float(distance))
        meta = dict(doc.metadata)
        chunks.append(
            RetrievedChunk(
                text=doc.page_content,
                metadata=meta,
                score=score,
                source_tier=1,
            )
        )
    return chunks


def retrieve_manual_chunks(
    query: str,
    manual_component_id: str | None = None,
    board_model: str = "raspberry_pi_4",
    k: int = 5,
) -> list[RetrievedChunk]:
    """Retrieve manual chunks for a query.

    `manual_component_id` is a component_id in the *manual* vocabulary (the ids
    the Chroma store was ingested with). When None, retrieval is purely semantic
    over the question text — used for iOS components that have no manual mapping.
    """
    key = cache_key(manual_component_id or "_semantic", board_model, "manual")
    cached = cache_get(key)
    if cached is not None:
        log_structured("cache_hit", key=key, source_type="manual")
        return cached

    store = _get_vectorstore()

    if manual_component_id:
        chunks = _search(store, query, {"component_id": manual_component_id}, k)

        # Widen to the subsystem if the component-specific filter is thin.
        if len(chunks) < 2:
            registry = load_registry()
            subsystem = registry.get(manual_component_id, {}).get("subsystem")
            if subsystem:
                chunks = _search(store, query, {"subsystem": subsystem}, k)

        # Last resort: pure semantic search so we never return empty on a typo.
        if not chunks:
            chunks = _search(store, query, None, k)
    else:
        chunks = _search(store, query, None, k)

    for c in chunks:
        c.source_tier = 1

    cache_set(key, chunks)
    log_structured(
        "manual_retrieval",
        manual_component_id=manual_component_id,
        hit_count=len(chunks),
        top_score=chunks[0].score if chunks else 0.0,
    )
    return chunks
