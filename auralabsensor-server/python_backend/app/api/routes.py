from fastapi import APIRouter

from app.api.schemas import AssistantRequest, AssistantResponse
from app.services.answer_service import generate_answer
from app.services.component_catalog import detect_in_text, to_manual_id
from app.services.manual_retriever import retrieve_manual_chunks
from app.services.ranker_service import rank_chunks
from app.utils.logging import log_structured
from app.utils.timing import reset_timings, timed, total_latency_ms

router = APIRouter()

# The iOS app only supports the Raspberry Pi 4.
BOARD_MODEL = "raspberry_pi_4"


@router.get("/health")
async def health() -> dict[str, str]:
    return {"status": "ok"}


@router.post("/query", response_model=AssistantResponse)
async def query(request: AssistantRequest) -> AssistantResponse:
    """iOS AR assistant endpoint.

    Request:  { "message": "<question>", "highlight": "<component id|null>" }
    Response: { "response": "<answer>", "highlight_components": ["<component id>", ...] }
    """
    reset_timings()

    # `highlight` is the component the user is currently pointing at (already
    # validated to a catalog id). If absent, try to infer a focus from the text.
    pointed = request.highlight
    focus = pointed or detect_in_text(request.message)
    manual_id = to_manual_id(focus)
    retrieval_query = f"{focus or ''} {request.message}".strip()

    with timed("manual_retrieval"):
        chunks = retrieve_manual_chunks(retrieval_query, manual_id, BOARD_MODEL)

    with timed("ranking"):
        ranked = rank_chunks(chunks)

    with timed("llm_synthesis"):
        response = await generate_answer(request, ranked, pointed_component=pointed)

    log_structured(
        "request_complete",
        pointed=pointed,
        focus=focus,
        manual_id=manual_id,
        highlight_components=response.highlight_components,
        retrieval_hits=len(ranked),
        latency_ms=total_latency_ms(),
    )
    return response
