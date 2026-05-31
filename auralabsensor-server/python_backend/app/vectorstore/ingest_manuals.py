"""Ingest official manuals from MANUAL_DOCS_DIR into ChromaDB."""

from __future__ import annotations

import json
import re
from pathlib import Path
from typing import Any

from langchain_chroma import Chroma
from langchain_community.embeddings import HuggingFaceEmbeddings
from langchain_core.documents import Document
from pypdf import PdfReader

from app.config import get_settings
from app.services.normalize_service import load_registry

EMBEDDING_MODEL = "sentence-transformers/all-MiniLM-L6-v2"
CHUNK_CHARS = 1600  # ~400 tokens heuristic
OVERLAP_CHARS = 200  # ~50 tokens overlap


def _read_file(path: Path) -> list[tuple[str, int | None]]:
    pages: list[tuple[str, int | None]] = []
    if path.suffix.lower() == ".pdf":
        reader = PdfReader(str(path))
        for i, page in enumerate(reader.pages, start=1):
            text = page.extract_text() or ""
            if text.strip():
                pages.append((text, i))
    else:
        text = path.read_text(encoding="utf-8", errors="ignore")
        if text.strip():
            pages.append((text, None))
    return pages


def _chunk_text(text: str) -> list[str]:
    chunks: list[str] = []
    start = 0
    while start < len(text):
        end = min(start + CHUNK_CHARS, len(text))
        chunk = text[start:end].strip()
        if chunk:
            chunks.append(chunk)
        if end >= len(text):
            break
        start = end - OVERLAP_CHARS
    return chunks


def _tag_component(chunk_text: str, registry: dict[str, Any]) -> tuple[str | None, str | None, list[str]]:
    lower = chunk_text.lower()
    best_id: str | None = None
    best_score = 0
    best_subsystem: str | None = None
    matched_aliases: list[str] = []

    for component_id, entry in registry.items():
        score = 0
        if component_id.lower().replace("_", " ") in lower:
            score += 3
        if component_id.lower() in lower:
            score += 2
        for term in entry.get("manual_search_terms", []):
            if term.lower() in lower:
                score += 2
        for alias in entry.get("aliases", []):
            if alias.lower() in lower:
                score += 1
                matched_aliases.append(alias)
        if score > best_score:
            best_score = score
            best_id = component_id
            best_subsystem = entry.get("subsystem")

    if best_score < 1:
        return None, None, []
    return best_id, best_subsystem, matched_aliases


def ingest(
    docs_dir: Path | None = None,
    persist_dir: Path | None = None,
    doc_version: str = "rpi3bp_v1.2",
) -> dict[str, Any]:
    settings = get_settings()
    docs_path = docs_dir or settings.manuals_path
    chroma_path = persist_dir or settings.chroma_path
    registry = load_registry()

    chroma_path.mkdir(parents=True, exist_ok=True)
    embeddings = HuggingFaceEmbeddings(model_name=EMBEDDING_MODEL)

    documents: list[Document] = []
    unmapped_sections: list[str] = []
    files = list(docs_path.glob("**/*")) if docs_path.exists() else []

    for file_path in files:
        if file_path.suffix.lower() not in {".pdf", ".txt", ".md"}:
            continue
        for page_text, page_num in _read_file(file_path):
            for chunk in _chunk_text(page_text):
                component_id, subsystem, aliases = _tag_component(chunk, registry)
                if not component_id:
                    preview = chunk[:80].replace("\n", " ")
                    unmapped_sections.append(preview)
                    continue
                entry = registry[component_id]
                for board_model in entry.get("board_models", ["raspberry_pi_3_b_plus"]):
                    section_title = subsystem or component_id
                    documents.append(
                        Document(
                            page_content=chunk,
                            metadata={
                                "component_id": component_id,
                                "aliases": json.dumps(entry.get("aliases", [])),
                                "board_model": board_model,
                                "subsystem": subsystem or entry.get("subsystem", ""),
                                "source_type": "official_manual",
                                "source_tier": 1,
                                "section_title": section_title,
                                "doc_version": doc_version,
                                "page_number": page_num or 0,
                            },
                        )
                    )

    if documents:
        Chroma.from_documents(
            documents=documents,
            embedding=embeddings,
            persist_directory=str(chroma_path),
            collection_name="auralab_manuals",
        )

    component_ids = sorted({d.metadata["component_id"] for d in documents})
    return {
        "chunk_count": len(documents),
        "component_ids": component_ids,
        "unmapped": unmapped_sections[:20],
    }


def main() -> None:
    stats = ingest()
    print(f"Chunk count: {stats['chunk_count']}")
    print(f"Unique component_ids: {', '.join(stats['component_ids']) or '(none)'}")
    if stats["unmapped"]:
        print("Sample unmapped chunk previews:")
        for preview in stats["unmapped"][:10]:
            print(f"  - {preview}")


if __name__ == "__main__":
    main()
