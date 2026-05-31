import time
from contextlib import contextmanager
from contextvars import ContextVar
from typing import Iterator

_request_timings: ContextVar[dict[str, float]] = ContextVar(
    "request_timings", default={}
)


def get_timings() -> dict[str, float]:
    return _request_timings.get()


def reset_timings() -> None:
    _request_timings.set({})


def set_timings(timings: dict[str, float]) -> None:
    _request_timings.set(timings)


@contextmanager
def timed(label: str) -> Iterator[None]:
    timings = dict(_request_timings.get() or {})
    start = time.perf_counter()
    try:
        yield
    finally:
        elapsed_ms = (time.perf_counter() - start) * 1000
        timings[label] = elapsed_ms
        _request_timings.set(timings)


def total_latency_ms() -> int:
    timings = _request_timings.get() or {}
    return int(sum(timings.values()))
