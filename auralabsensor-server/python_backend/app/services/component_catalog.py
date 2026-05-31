"""iOS AR app component catalog and mapping to the manual vector-store vocabulary.

The iOS app (AuraLabSensor / AssistantClient.swift) speaks a fixed catalog of
component ids. The backend contract is:

    Send:    { "message": "<question>", "highlight": "<component id|null>" }
    Receive: { "response": "<answer>", "highlight_component": "<component id|null>" }

The ingested manuals in Chroma were indexed under an older, different vocabulary
(USB_DP, GPIO17, HDMI_PORT, ...). This module owns the iOS catalog, validates ids,
and maps iOS ids to the manual vocabulary for retrieval filtering. Ids with no
mapping fall back to pure semantic search.
"""

# Exact vocabulary used by the iOS app (the AR component node names).
CATALOG: list[str] = [
    "SoC",
    "WirelessChip",
    "EthernetController",
    "Ethernet",
    "USB_1",
    "USB_2",
    "HDMI",
    "3.5AV",
    "MicroUSB",
    "SDCard",
    "DSI_DP",
    "CSI",
    "PoE_Header",
    "GPIO",
]
CATALOG_SET = set(CATALOG)

# Map iOS catalog ids -> component_id used in the ingested Chroma manuals.
# Unmapped ids (SoC, WirelessChip, SDCard, CSI, DSI_DP, PoE_Header, 3.5AV)
# fall back to pure semantic search (no metadata filter).
IOS_TO_MANUAL: dict[str, str] = {
    "HDMI": "HDMI_PORT",
    "Ethernet": "ETHERNET",
    "EthernetController": "ETHERNET",
    "GPIO": "GPIO17",
    "USB_1": "USB_DP",
    "USB_2": "USB_DP",
    "MicroUSB": "5V_PWR",  # micro-USB is the power input on the Pi
}

# Lowercased keyword hints -> catalog id, for detecting a component referenced in
# free text when the iOS client did not send an explicit `highlight`.
# Longer / more specific phrases are checked first (see detect_in_text).
_KEYWORDS: dict[str, str] = {
    "ethernet controller": "EthernetController",
    "power over ethernet": "PoE_Header",
    "display port": "DSI_DP",
    "audio jack": "3.5AV",
    "headphone": "3.5AV",
    "micro usb": "MicroUSB",
    "microusb": "MicroUSB",
    "power input": "MicroUSB",
    "sd card": "SDCard",
    "sdcard": "SDCard",
    "micro sd": "SDCard",
    "wi-fi": "WirelessChip",
    "wifi": "WirelessChip",
    "bluetooth": "WirelessChip",
    "wireless": "WirelessChip",
    "ethernet": "Ethernet",
    "network port": "Ethernet",
    "processor": "SoC",
    "cpu": "SoC",
    "hdmi": "HDMI",
    "camera": "CSI",
    "csi": "CSI",
    "dsi": "DSI_DP",
    "poe": "PoE_Header",
    "storage": "SDCard",
    "gpio": "GPIO",
    "pin header": "GPIO",
    "soc": "SoC",
    "usb": "USB_1",
}


def is_valid(component_id: str | None) -> bool:
    """True if component_id is exactly a catalog id."""
    return component_id in CATALOG_SET


def normalize_id(raw: str | None) -> str | None:
    """Return the catalog id matching `raw` (tolerant of case/format), else None."""
    if not raw:
        return None
    r = raw.strip()
    if r in CATALOG_SET:
        return r

    def canon(s: str) -> str:
        return s.lower().replace("-", "").replace("_", "").replace(" ", "").replace(".", "")

    target = canon(r)
    for cid in CATALOG:
        if canon(cid) == target:
            return cid
    return None


def to_manual_id(component_id: str | None) -> str | None:
    """Map an iOS catalog id to the manual vector-store component_id.

    Returns None when there is no mapping (caller should use semantic-only search).
    """
    if not component_id:
        return None
    return IOS_TO_MANUAL.get(component_id)


def detect_in_text(text: str) -> str | None:
    """Best-effort: find a catalog component referenced in free text.

    Used only when the client did not send an explicit `highlight`. Returns the
    catalog id of the first (most specific) keyword found, or None.
    """
    if not text:
        return None
    low = " " + text.lower() + " "
    for kw in sorted(_KEYWORDS, key=len, reverse=True):
        if kw in low:
            return _KEYWORDS[kw]
    return None
