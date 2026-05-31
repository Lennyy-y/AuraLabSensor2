from functools import lru_cache
from pathlib import Path

from pydantic_settings import BaseSettings, SettingsConfigDict

_BACKEND_ROOT = Path(__file__).resolve().parent.parent


class Settings(BaseSettings):
    model_config = SettingsConfigDict(
        env_file=str(_BACKEND_ROOT / ".env"),
        env_file_encoding="utf-8",
        extra="ignore",
    )

    groq_api_key: str = ""
    chroma_persist_dir: str = "./app/vectorstore/chroma_db"
    manual_docs_dir: str = "./docs/manuals"
    max_audio_seconds: int = 10
    audio_sample_rate: int = 16000
    log_level: str = "INFO"
    enable_tts: bool = False
    enable_web_retrieval: bool = False
    enable_community_retrieval: bool = False

    @property
    def chroma_path(self) -> Path:
        p = Path(self.chroma_persist_dir)
        if not p.is_absolute():
            p = _BACKEND_ROOT / p
        return p.resolve()

    @property
    def manuals_path(self) -> Path:
        p = Path(self.manual_docs_dir)
        if not p.is_absolute():
            if "docs/manuals" in str(p).replace("\\", "/"):
                p = _BACKEND_ROOT.parent / "docs" / "manuals"
            else:
                p = _BACKEND_ROOT / p
        return p.resolve()

    @property
    def registry_path(self) -> Path:
        return (_BACKEND_ROOT / "component_registry.json").resolve()


@lru_cache
def get_settings() -> Settings:
    return Settings()
