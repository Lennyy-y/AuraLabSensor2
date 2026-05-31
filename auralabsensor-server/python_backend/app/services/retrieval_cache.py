import time
from collections import OrderedDict
from typing import Any, Generic, TypeVar

T = TypeVar("T")

CACHE_MAX = 100
CACHE_TTL_SEC = 300


class LRUCache(Generic[T]):
    def __init__(self, max_size: int = CACHE_MAX, ttl_sec: int = CACHE_TTL_SEC) -> None:
        self._max = max_size
        self._ttl = ttl_sec
        self._store: OrderedDict[str, tuple[float, T]] = OrderedDict()

    def get(self, key: str) -> T | None:
        if key not in self._store:
            return None
        ts, value = self._store[key]
        if time.time() - ts > self._ttl:
            del self._store[key]
            return None
        self._store.move_to_end(key)
        return value

    def set(self, key: str, value: T) -> None:
        if key in self._store:
            self._store.move_to_end(key)
        self._store[key] = (time.time(), value)
        while len(self._store) > self._max:
            self._store.popitem(last=False)


_retrieval_cache: LRUCache[list[Any]] = LRUCache()


def cache_get(key: str) -> list[Any] | None:
    return _retrieval_cache.get(key)


def cache_set(key: str, value: list[Any]) -> None:
    _retrieval_cache.set(key, value)


def cache_key(component_id: str, board_model: str, source_type: str) -> str:
    return f"{component_id}|{board_model}|{source_type}"
