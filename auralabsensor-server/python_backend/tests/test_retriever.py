from app.api.schemas import RetrievedChunk
from app.services.component_catalog import detect_in_text, normalize_id, to_manual_id
from app.services.manual_retriever import retrieve_manual_chunks
from app.services.ranker_service import rank_chunks


def test_mapped_component_returns_tier1_chunks():
    # USB_1 (iOS) maps to USB_DP (manual vocab)
    manual_id = to_manual_id("USB_1")
    assert manual_id == "USB_DP"
    chunks = retrieve_manual_chunks("USB differential pair data line", manual_id, k=5)
    assert len(chunks) >= 1
    assert all(c.source_tier == 1 for c in chunks)


def test_unmapped_component_semantic_only():
    # SoC has no manual mapping -> None -> pure semantic search (still returns chunks)
    assert to_manual_id("SoC") is None
    chunks = retrieve_manual_chunks("main processor system on chip", None, k=5)
    assert isinstance(chunks, list)


def test_catalog_normalization_and_detection():
    assert normalize_id("hdmi") == "HDMI"
    assert to_manual_id("HDMI") == "HDMI_PORT"
    assert detect_in_text("how do I connect the camera?") == "CSI"


def test_ranker_preserves_tier1():
    chunks = [
        RetrievedChunk(text="web", metadata={}, score=0.99, source_tier=2),
        RetrievedChunk(text="manual", metadata={}, score=0.5, source_tier=1),
    ]
    ranked = rank_chunks(chunks, max_chunks=8)
    assert any(c.source_tier == 1 for c in ranked)
