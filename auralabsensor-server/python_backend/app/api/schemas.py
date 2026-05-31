from typing import Any, Optional

from pydantic import BaseModel, Field, field_validator

from app.services.component_catalog import normalize_id


class AssistantRequest(BaseModel):
    """Request sent by the iOS AR app (AssistantClient.swift)."""

    message: str
    highlight: Optional[str] = None  # component the user is currently pointing at, or null

    @field_validator("message")
    @classmethod
    def _message_not_empty(cls, v: str) -> str:
        if not v or not v.strip():
            raise ValueError("message must be a non-empty string")
        return v.strip()

    @field_validator("highlight")
    @classmethod
    def _validate_highlight(cls, v: Optional[str]) -> Optional[str]:
        if v is None or v == "":
            return None
        cid = normalize_id(v)
        if cid is None:
            raise ValueError(
                "highlight must be a catalog component id or null "
                "(SoC, WirelessChip, EthernetController, Ethernet, USB_1, USB_2, "
                "HDMI, 3.5AV, MicroUSB, SDCard, DSI_DP, CSI, PoE_Header, GPIO)"
            )
        return cid


class AssistantResponse(BaseModel):
    """Response decoded by the iOS AR app."""

    response: str
    # All components to glow simultaneously on the AR view (held as one highlight).
    highlight_components: list[str] = Field(default_factory=list)
    # Legacy single-component field, kept for backward compatibility: the first of
    # highlight_components, or null. New clients should read highlight_components.
    highlight_component: Optional[str] = None


class RetrievedChunk(BaseModel):
    text: str
    metadata: dict[str, Any] = Field(default_factory=dict)
    score: float = 0.0
    source_tier: int = 1
