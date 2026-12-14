"""API tests for POST /api/v1/voice/parse-lot."""

import os
import sys
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import AsyncMock, MagicMock, patch

from fastapi import FastAPI
from fastapi.exceptions import HTTPException
from fastapi.testclient import TestClient

BACKEND_DIR = Path(__file__).resolve().parents[1]
if str(BACKEND_DIR) not in sys.path:
    sys.path.insert(0, str(BACKEND_DIR))

# Provide dummy env vars before importing app.core.config in isolated test runs
os.environ.setdefault("DATABASE_URL", "postgresql+asyncpg://test:test@localhost:5432/test")
os.environ.setdefault("SECRET_KEY", "test-secret-key-at-least-32-characters-long")

try:
    import pydantic_settings  # noqa: F401
except ModuleNotFoundError:
    import types
    from pydantic import BaseModel

    ps_stub = types.ModuleType("pydantic_settings")

    class _BaseSettings(BaseModel):
        def __init__(self, **kwargs):
            merged = {}
            for name, field in self.__class__.model_fields.items():
                if name in os.environ:
                    merged[name] = os.environ[name]
            merged.update(kwargs)
            super().__init__(**merged)

    ps_stub.BaseSettings = _BaseSettings
    ps_stub.SettingsConfigDict = lambda **kwargs: {}
    sys.modules["pydantic_settings"] = ps_stub

try:
    import sqlalchemy  # noqa: F401
except ModuleNotFoundError:
    # Minimal stub only when running unit tests outside full backend virtualenv
    import types

    async def _stub_get_current_user():
        from app.core.errors import AuthenticationError

        raise AuthenticationError("Authorization header with Bearer token is required.")

    deps_stub = types.ModuleType("app.api.deps")
    deps_stub.get_current_user = _stub_get_current_user
    sys.modules["app.api.deps"] = deps_stub

    schema_stub = types.ModuleType("app.models.schema")
    schema_stub.User = object
    sys.modules["app.models.schema"] = schema_stub

from app.api.deps import get_current_user
from app.api.v1.voice import MAX_AUDIO_BYTES, router as voice_router
from app.core.config import settings
from app.core.errors import AppError, app_error_handler, generic_http_error_handler


def _build_test_app() -> FastAPI:
    app = FastAPI()
    app.add_exception_handler(AppError, app_error_handler)
    app.add_exception_handler(HTTPException, generic_http_error_handler)
    app.include_router(voice_router, prefix="/api/v1")
    return app


class TestVoiceApi(unittest.TestCase):
    def setUp(self):
        self.app = _build_test_app()
        self.dummy_user = SimpleNamespace(id="user-1", collector_id="KC-C-7821", is_active=True)

    def _override_auth(self):
        self.app.dependency_overrides[get_current_user] = lambda: self.dummy_user

    def test_requires_authentication(self):
        client = TestClient(self.app)
        res = client.post(
            "/api/v1/voice/parse-lot",
            files={"audio": ("sample.m4a", b"fake-audio-bytes", "audio/mp4")},
        )
        self.assertEqual(res.status_code, 401)

    def test_rejects_empty_audio(self):
        self._override_auth()
        client = TestClient(self.app)
        res = client.post(
            "/api/v1/voice/parse-lot",
            files={"audio": ("empty.m4a", b"", "audio/mp4")},
        )
        self.assertEqual(res.status_code, 400)
        self.assertEqual(res.json()["error"]["code"], "EMPTY_AUDIO")

    def test_rejects_invalid_format(self):
        self._override_auth()
        client = TestClient(self.app)
        res = client.post(
            "/api/v1/voice/parse-lot",
            files={"audio": ("notes.txt", b"hello", "text/plain")},
        )
        self.assertEqual(res.status_code, 400)
        self.assertEqual(res.json()["error"]["code"], "INVALID_AUDIO_FORMAT")

    def test_rejects_oversized_audio(self):
        self._override_auth()
        client = TestClient(self.app)
        oversized = b"0" * (MAX_AUDIO_BYTES + 1024)
        res = client.post(
            "/api/v1/voice/parse-lot",
            files={"audio": ("large.m4a", oversized, "audio/m4a")},
        )
        self.assertEqual(res.status_code, 413)
        self.assertEqual(res.json()["error"]["code"], "FILE_TOO_LARGE")

    def test_missing_groq_api_key_returns_503(self):
        self._override_auth()
        client = TestClient(self.app)
        with patch.object(settings, "GROQ_API_KEY", None):
            res = client.post(
                "/api/v1/voice/parse-lot",
                files={"audio": ("clip.m4a", b"fake-m4a-content", "audio/x-m4a")},
            )
        self.assertEqual(res.status_code, 503)
        self.assertEqual(res.json()["error"]["code"], "VOICE_SERVICE_UNAVAILABLE")

    def test_successful_groq_transcription_and_parse(self):
        self._override_auth()
        client = TestClient(self.app)

        mock_resp = MagicMock()
        mock_resp.status_code = 200
        mock_resp.json.return_value = {"text": "वीस किलो पीसीबी"}

        mock_client = AsyncMock()
        mock_client.__aenter__.return_value = mock_client
        mock_client.post.return_value = mock_resp

        with (
            patch.object(settings, "GROQ_API_KEY", "gsk_test_dummy"),
            patch.object(settings, "GROQ_ENABLE_LLM_PARSER", False),
            patch("app.services.voice_service.httpx.AsyncClient", return_value=mock_client),
        ):
            res = client.post(
                "/api/v1/voice/parse-lot",
                data={"lang": "auto"},
                files={"audio": ("lot.m4a", b"fake-m4a-content", "audio/aac")},
            )

        self.assertEqual(res.status_code, 200)
        body = res.json()
        self.assertEqual(body["transcript"], "वीस किलो पीसीबी")
        self.assertEqual(body["category"], "PCB")
        self.assertEqual(body["weight_kg"], 20.0)
        self.assertEqual(body["status"], "success")
        self.assertEqual(body["source"], "deterministic")
        self.assertTrue(body["requires_confirmation"])
        self.assertIsNone(body["clarification_prompt"])

        # Ensure language="en" was NOT forced when lang="auto"
        call_kwargs = mock_client.post.call_args.kwargs
        self.assertEqual(call_kwargs["data"]["model"], settings.GROQ_STT_MODEL)
        self.assertNotIn("language", call_kwargs["data"])

    def test_rate_limited_groq_returns_429(self):
        self._override_auth()
        client = TestClient(self.app)

        mock_resp = MagicMock()
        mock_resp.status_code = 429

        mock_client = AsyncMock()
        mock_client.__aenter__.return_value = mock_client
        mock_client.post.return_value = mock_resp

        with (
            patch.object(settings, "GROQ_API_KEY", "gsk_test_dummy"),
            patch("app.services.voice_service.httpx.AsyncClient", return_value=mock_client),
        ):
            res = client.post(
                "/api/v1/voice/parse-lot",
                files={"audio": ("lot.wav", b"fake-wav", "audio/wav")},
            )

        self.assertEqual(res.status_code, 429)
        self.assertEqual(res.json()["error"]["code"], "VOICE_RATE_LIMITED")


if __name__ == "__main__":
    unittest.main()
