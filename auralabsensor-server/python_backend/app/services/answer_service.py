from app.api.schemas import AssistantRequest, AssistantResponse, RetrievedChunk
from app.chains.langchain_pipeline import synthesize_answer
from app.utils.logging import log_structured

FALLBACK_RESPONSE = (
    "Sorry, I could not find an answer for that right now. "
    "Please check the Raspberry Pi documentation."
)


async def generate_answer(
    request: AssistantRequest,
    chunks: list[RetrievedChunk],
    pointed_component: str | None = None,
) -> AssistantResponse:
    """Produce the iOS-facing {response, highlight_components} answer."""
    text, highlights = synthesize_answer(request.message, pointed_component, chunks)

    if not text:
        text = FALLBACK_RESPONSE

    log_structured(
        "llm_synthesis",
        highlights=highlights,
        evidence_count=len(chunks),
    )

    return AssistantResponse(
        response=text,
        highlight_components=highlights,
        highlight_component=highlights[0] if highlights else None,
    )
