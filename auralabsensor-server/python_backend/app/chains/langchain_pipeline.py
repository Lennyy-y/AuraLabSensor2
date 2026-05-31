import re

from fastapi import HTTPException
from groq import APIStatusError
from langchain_core.messages import HumanMessage, SystemMessage, ToolMessage
from langchain_core.tools import tool
from langchain_groq import ChatGroq

from app.api.schemas import RetrievedChunk
from app.chains.prompts import HUMAN_PROMPT_TEMPLATE, SYSTEM_PROMPT
from app.config import get_settings
from app.services.component_catalog import normalize_id
from app.services.web_retriever import web_search as _web_search

# Strip symbols that text-to-speech reads awkwardly.
_SPEECH_SYMBOLS = re.compile(r"[+/_#*`]")
# Allow enough turns for: web_search -> (read results) -> highlight -> final answer.
_MAX_TOOL_TURNS = 5

# Some models (e.g. Groq llama) sometimes emit tool calls as literal text inside
# the answer instead of as structured tool_calls, e.g.:
#   <function=highlight_component>{"component_id": "MicroUSB"}</function>
#   <function=highlight component>("component id": "MicroUSB"}< function>
# These regexes strip such artifacts from the spoken answer and recover the id.
# Full block: <function=...> ...args... </function>  (also tolerates "< function>").
_TOOL_CALL_BLOCK = re.compile(
    r"<\s*function\b[^>]*>.*?<\s*/?\s*function\s*>",
    re.IGNORECASE | re.DOTALL,
)
# Any leftover stray opening/closing function tag (malformed / unterminated).
_TOOL_CALL_STRAY = re.compile(
    r"<\s*/?\s*function\b[^>]*>",
    re.IGNORECASE,
)
# Matches every component id mentioned in an artifact (handles "component_id",
# "component_ids", and a list of quoted ids like ["USB_1", "USB_2"]).
_INLINE_COMPONENT_ID = re.compile(
    r"component[_ ]?ids?[\"'\s:=]*\[?([^\]\}<]+)",
    re.IGNORECASE,
)
_INLINE_ID_TOKEN = re.compile(r"[A-Za-z0-9_.]+")


def _strip_tool_artifacts(text: str) -> tuple[str, list[str]]:
    """Remove inline tool-call/function-call text from a model answer.

    Returns (cleaned_text, recovered_component_ids). The recovered ids are the
    (normalized) component ids mentioned in any stripped highlight artifact, so a
    highlight is still emitted even if the structured tool call was missed.
    """
    if not text:
        return "", []

    recovered: list[str] = []
    for match in _TOOL_CALL_BLOCK.finditer(text):
        snippet = match.group(0)
        if "highlight" in snippet.lower():
            id_match = _INLINE_COMPONENT_ID.search(snippet)
            if id_match:
                for token in _INLINE_ID_TOKEN.findall(id_match.group(1)):
                    cid = normalize_id(token)
                    if cid and cid not in recovered:
                        recovered.append(cid)

    cleaned = _TOOL_CALL_BLOCK.sub(" ", text)
    cleaned = _TOOL_CALL_STRAY.sub(" ", cleaned)
    return cleaned, recovered


@tool
def highlight_components(component_ids: list[str]) -> str:
    """Make one or more physical components glow together on the user's AR view of the Raspberry Pi board so they can see where they are.

    Call this whenever the user needs to locate part(s). Pass every relevant component in a
    single call as a list; they all glow simultaneously. Each id MUST be one of:
    SoC, WirelessChip, EthernetController, Ethernet, USB_1, USB_2, HDMI, 3.5AV,
    MicroUSB, SDCard, DSI_DP, CSI, PoE_Header, GPIO.
    For example, to highlight both USB ports pass ["USB_1", "USB_2"].
    """
    return f"{', '.join(component_ids)} are now glowing on the AR board."


@tool
def web_search(query: str) -> str:
    """Search the internet for up-to-date or supplementary information about the user's question.

    Use this when the manual evidence is missing, thin, or does not fully answer the question
    (for example: current specifications, prices, compatibility, how-to steps, or components not
    covered by the manuals). Pass a concise search query. Returns reputable web result snippets
    with their source URLs. Combine these with the manual evidence to form your final answer.
    """
    return _web_search(query)


def _build_evidence_block(chunks: list[RetrievedChunk]) -> str:
    parts: list[str] = []
    for i, chunk in enumerate(chunks, start=1):
        title = chunk.metadata.get("section_title", "section")
        parts.append(f"[chunk={i} score={chunk.score:.3f} section={title}]\n{chunk.text}")
    return "\n\n".join(parts) if parts else "(no manual evidence retrieved)"


def _get_llm() -> ChatGroq:
    settings = get_settings()
    return ChatGroq(
        model="llama-3.3-70b-versatile",
        temperature=0.2,
        max_tokens=400,
        api_key=settings.groq_api_key or None,
    )


def _clean_speech(text: str) -> str:
    text = _SPEECH_SYMBOLS.sub(" ", text or "")
    return re.sub(r"\s+", " ", text).strip()


def synthesize_answer(
    message: str,
    pointed_component: str | None,
    chunks: list[RetrievedChunk],
) -> tuple[str, list[str]]:
    """Run the LLM with the highlight and web-search tools bound.

    The model grounds its answer in the supplied manual `chunks`, may call
    `web_search` to gather supplementary information, and may call
    `highlight_components` to glow one or more parts together. It then fuses
    everything into one concise spoken answer.

    Returns (spoken_answer_text, highlight_component_ids).
    """
    human = HUMAN_PROMPT_TEMPLATE.format(
        pointed=pointed_component or "nothing in particular",
        message=message,
        evidence_block=_build_evidence_block(chunks),
    )
    llm = _get_llm().bind_tools([highlight_components, web_search])
    messages = [SystemMessage(content=SYSTEM_PROMPT), HumanMessage(content=human)]

    highlights: list[str] = []
    text = ""

    try:
        for _ in range(_MAX_TOOL_TURNS):
            ai = llm.invoke(messages)
            messages.append(ai)
            tool_calls = getattr(ai, "tool_calls", None) or []
            if tool_calls:
                for call in tool_calls:
                    name = call.get("name", "")
                    args = call.get("args") or {}
                    call_id = call.get("id", "")
                    if name == "web_search":
                        result = _web_search(args.get("query", ""))
                        messages.append(ToolMessage(content=result, tool_call_id=call_id))
                    elif name == "highlight_components":
                        raw_ids = args.get("component_ids")
                        if isinstance(raw_ids, str):
                            raw_ids = [raw_ids]
                        elif not isinstance(raw_ids, list):
                            # Tolerate the legacy single-id arg name.
                            single = args.get("component_id")
                            raw_ids = [single] if single else []
                        glowing: list[str] = []
                        for raw in raw_ids:
                            cid = normalize_id(raw)
                            if cid and cid not in highlights:
                                highlights.append(cid)
                            if cid and cid not in glowing:
                                glowing.append(cid)
                        label = ", ".join(glowing) if glowing else "The component(s)"
                        messages.append(
                            ToolMessage(
                                content=f"{label} are now glowing on the AR board.",
                                tool_call_id=call_id,
                            )
                        )
                    else:
                        messages.append(
                            ToolMessage(content="Unknown tool.", tool_call_id=call_id)
                        )
                # Loop again so the model can use the results / produce its answer.
                continue
            text = ai.content if isinstance(ai.content, str) else str(ai.content)
            break
    except APIStatusError as exc:
        # Upstream Groq API error (e.g. rate limit, bad key, quota).
        # Surface a clean message instead of a raw 500 traceback.
        provider_msg = getattr(exc, "message", None) or str(exc)
        raise HTTPException(
            status_code=502,
            detail=f"LLM provider error ({exc.status_code}): {provider_msg}",
        ) from exc

    cleaned, recovered = _strip_tool_artifacts(text)
    for cid in recovered:
        if cid not in highlights:
            highlights.append(cid)
    return _clean_speech(cleaned), highlights
