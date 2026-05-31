import pytest
from pydantic import ValidationError

from app.api.schemas import AssistantRequest, AssistantResponse


def test_valid_request_passes():
    req = AssistantRequest(message="What does this chip do?", highlight="SoC")
    assert req.message == "What does this chip do?"
    assert req.highlight == "SoC"


def test_highlight_optional():
    req = AssistantRequest(message="Where is the camera connector?")
    assert req.highlight is None


def test_empty_message_raises():
    with pytest.raises(ValidationError):
        AssistantRequest(message="   ")


def test_highlight_normalized_from_loose_form():
    # case / format tolerant -> canonical catalog id
    assert AssistantRequest(message="hi", highlight="soc").highlight == "SoC"
    assert AssistantRequest(message="hi", highlight="usb_1").highlight == "USB_1"


def test_invalid_highlight_raises():
    with pytest.raises(ValidationError):
        AssistantRequest(message="hi", highlight="NOT_A_PART")


def test_response_shape():
    resp = AssistantResponse(
        response="Those are the two USB ports.",
        highlight_components=["USB_1", "USB_2"],
        highlight_component="USB_1",
    )
    data = resp.model_dump()
    assert set(data.keys()) == {"response", "highlight_components", "highlight_component"}
    assert data["highlight_components"] == ["USB_1", "USB_2"]
    assert data["highlight_component"] == "USB_1"


def test_response_highlight_defaults_empty():
    resp = AssistantResponse(response="Sure.")
    data = resp.model_dump()
    assert data["highlight_components"] == []
    assert data["highlight_component"] is None
