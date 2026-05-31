from unittest.mock import patch

import pytest
from fastapi.testclient import TestClient

from app.main import app


def _mock_llm(*args, **kwargs):
    # synthesize_answer(message, pointed_component, chunks) -> (text, [highlight ids])
    return "The SoC is the main processor on the board.", ["SoC"]


@pytest.fixture
def client():
    return TestClient(app)


def test_query_endpoint_contract(client):
    with patch("app.services.answer_service.synthesize_answer", side_effect=_mock_llm):
        resp = client.post(
            "/query",
            json={"message": "What does the main chip do?", "highlight": "SoC"},
        )
    assert resp.status_code == 200
    data = resp.json()
    assert set(data.keys()) == {"response", "highlight_components", "highlight_component"}
    assert data["response"]
    assert data["highlight_components"] == ["SoC"]
    assert data["highlight_component"] == "SoC"  # legacy first-id


def test_query_without_highlight(client):
    with patch("app.services.answer_service.synthesize_answer", side_effect=_mock_llm):
        resp = client.post("/query", json={"message": "Where is the processor?"})
    assert resp.status_code == 200
    assert resp.json()["highlight_components"] == ["SoC"]


def test_invalid_highlight_rejected(client):
    resp = client.post("/query", json={"message": "hi", "highlight": "NOT_A_PART"})
    assert resp.status_code == 422


def test_missing_message_rejected(client):
    resp = client.post("/query", json={"highlight": "SoC"})
    assert resp.status_code == 422


def test_no_external_http_for_unmapped_component(monkeypatch):
    # SoC has no manual mapping -> semantic-only retrieval, no outbound web calls.
    with patch("httpx.Client.get") as mock_get:
        with patch("app.services.answer_service.synthesize_answer", side_effect=_mock_llm):
            client = TestClient(app)
            client.post("/query", json={"message": "what is the soc", "highlight": "SoC"})
        mock_get.assert_not_called()


def test_health(client):
    assert client.get("/health").json() == {"status": "ok"}
