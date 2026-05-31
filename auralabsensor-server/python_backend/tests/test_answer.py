from unittest.mock import patch

import pytest

from app.api.schemas import AssistantRequest, RetrievedChunk
from app.services.answer_service import FALLBACK_RESPONSE, generate_answer


@pytest.mark.asyncio
async def test_generate_answer_passes_through_text_and_highlight():
    request = AssistantRequest(message="Where is the main processor?", highlight=None)
    chunks = [RetrievedChunk(text="The SoC runs the OS.", metadata={}, score=0.9, source_tier=1)]

    with patch(
        "app.services.answer_service.synthesize_answer",
        return_value=("The SoC is the brain of the board.", ["SoC"]),
    ):
        resp = await generate_answer(request, chunks)

    assert resp.response == "The SoC is the brain of the board."
    assert resp.highlight_components == ["SoC"]
    assert resp.highlight_component == "SoC"


@pytest.mark.asyncio
async def test_generate_answer_multiple_highlights():
    request = AssistantRequest(message="Where are the USB ports?", highlight=None)
    with patch(
        "app.services.answer_service.synthesize_answer",
        return_value=("There are two USB ports on the right edge.", ["USB_1", "USB_2"]),
    ):
        resp = await generate_answer(request, [])

    assert resp.highlight_components == ["USB_1", "USB_2"]
    assert resp.highlight_component == "USB_1"  # legacy = first


@pytest.mark.asyncio
async def test_generate_answer_no_highlight():
    request = AssistantRequest(message="What is a Raspberry Pi?")
    with patch(
        "app.services.answer_service.synthesize_answer",
        return_value=("It is a small single-board computer.", []),
    ):
        resp = await generate_answer(request, [])

    assert resp.highlight_components == []
    assert resp.highlight_component is None
    assert "single-board" in resp.response


@pytest.mark.asyncio
async def test_generate_answer_empty_text_falls_back():
    request = AssistantRequest(message="hmm")
    with patch(
        "app.services.answer_service.synthesize_answer",
        return_value=("", []),
    ):
        resp = await generate_answer(request, [])

    assert resp.response == FALLBACK_RESPONSE
