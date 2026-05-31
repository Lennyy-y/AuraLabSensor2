from fastapi import FastAPI, Request
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from starlette.middleware.base import BaseHTTPMiddleware

from app.api.routes import router
from app.utils.logging import setup_logging
from app.utils.timing import get_timings

MAX_BODY_BYTES = 2 * 1024 * 1024


class BodySizeLimitMiddleware(BaseHTTPMiddleware):
    async def dispatch(self, request: Request, call_next):
        content_length = request.headers.get("content-length")
        if content_length and int(content_length) > MAX_BODY_BYTES:
            return JSONResponse(
                status_code=413,
                content={"error": "Request body too large", "request_id": ""},
            )
        return await call_next(request)


class TimingMiddleware(BaseHTTPMiddleware):
    async def dispatch(self, request: Request, call_next):
        request.state.timings = get_timings() or {}
        response = await call_next(request)
        return response


def create_app() -> FastAPI:
    setup_logging()
    app = FastAPI(title="AuraLab Module C", version="1.0.0")
    app.add_middleware(BodySizeLimitMiddleware)
    app.add_middleware(TimingMiddleware)
    app.include_router(router)

    @app.exception_handler(RequestValidationError)
    async def validation_handler(request: Request, exc: RequestValidationError):
        return JSONResponse(
            status_code=422,
            content={"error": "Validation failed", "details": exc.errors()},
        )

    @app.exception_handler(Exception)
    async def generic_handler(request: Request, exc: Exception):
        # Return the iOS-decodable shape so the app can surface a message.
        return JSONResponse(
            status_code=500,
            content={
                "response": "Sorry, something went wrong on the server.",
                "highlight_components": [],
                "highlight_component": None,
            },
        )

    return app


app = create_app()
