import os
import shutil
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))

os.environ.setdefault("GROQ_API_KEY", "test-key")
os.environ.setdefault("ENABLE_WEB_RETRIEVAL", "false")
os.environ.setdefault("ENABLE_COMMUNITY_RETRIEVAL", "false")
os.environ.setdefault("ENABLE_TTS", "false")


@pytest.fixture
def registry():
    from app.services.normalize_service import load_registry

    return load_registry()


@pytest.fixture(scope="session")
def indexed_chroma(tmp_path_factory):
    """Session-scoped Chroma index built from sample manual fixture."""
    from app.config import get_settings
    from app.vectorstore.ingest_manuals import ingest

    get_settings.cache_clear()
    chroma_dir = tmp_path_factory.mktemp("chroma")
    docs_dir = tmp_path_factory.mktemp("manuals")
    fixture = Path(__file__).parent / "fixtures" / "sample_manual_usb.txt"
    shutil.copy(fixture, docs_dir / "rpi3_manual.txt")

    os.environ["CHROMA_PERSIST_DIR"] = str(chroma_dir)
    os.environ["MANUAL_DOCS_DIR"] = str(docs_dir)
    get_settings.cache_clear()

    stats = ingest(docs_dir=docs_dir, persist_dir=chroma_dir)
    assert stats["chunk_count"] > 0, "ingest produced no chunks"
    yield chroma_dir
    get_settings.cache_clear()


@pytest.fixture(autouse=True)
def _use_indexed_chroma(indexed_chroma, monkeypatch):
    monkeypatch.setenv("CHROMA_PERSIST_DIR", str(indexed_chroma))
    from app.config import get_settings

    get_settings.cache_clear()
