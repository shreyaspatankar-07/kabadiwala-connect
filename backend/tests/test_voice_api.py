"""API tests for POST /api/v1/voice/parse-lot."""

import os
import sys
import unittest
import uuid
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import AsyncMock, MagicMock, patch

import httpx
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

    async def _stub_get_optional_current_user():
        return None

    async def _stub_get_db():
        yield None

    deps_stub = types.ModuleType("app.api.deps")
    deps_stub.get_current_user = _stub_get_current_user
    deps_stub.get_optional_current_user = _stub_get_optional_current_user
    deps_stub.get_db = _stub_get_db
    sys.modules["app.api.deps"] = deps_stub

    schema_stub = types.ModuleType("app.models.schema")
    schema_stub.User = object
    sys.modules["app.models.schema"] = schema_stub

from datetime import timedelta

from app.api.deps import get_db, get_optional_current_user
from app.api.v1.voice import MAX_AUDIO_BYTES, router as voice_router
from app.core.config import settings
from app.core.errors import AppError, app_error_handler, generic_http_error_handler
from app.core.security import create_access_token


def _build_test_app() -> FastAPI:
    app = FastAPI()
    app.add_exception_handler(AppError, app_error_handler)
    app.add_exception_handler(HTTPException, generic_http_error_handler)
    app.include_router(voice_router, prefix="/api/v1")
    return app


class _FakeResult:
    def __init__(self, value):
        self._value = value

    def scalar_one_or_none(self):
        return self._value


class _FakeSession:
    """Stands in for AsyncSession so get_current_user can resolve a User row."""

    def __init__(self, user):
        self._user = user

    async def execute(self, *args, **kwargs):
        return _FakeResult(self._user)


class TestVoiceApi(unittest.TestCase):
    def setUp(self):
        self.app = _build_test_app()
        self.user_id = uuid.uuid4()
        self.dummy_user = SimpleNamespace(
            id=self.user_id,
            collector_id="KC-C-7821",
            role=SimpleNamespace(value="collector"),
            is_active=True,
        )
        # The voice endpoint must never require a live DB to authenticate.
        self.app.dependency_overrides[get_db] = lambda: _FakeSession(self.dummy_user)

    def _override_auth(self):
        self.app.dependency_overrides[get_optional_current_user] = lambda: self.dummy_user

    def _voice_upload(self, client: TestClient, **kwargs):
        return client.post(
            "/api/v1/voice/parse-lot",
            files={"audio": ("sample.m4a", b"fake-audio-bytes", "audio/mp4")},
            **kwargs,
        )

    def test_collector_session_without_jwt_is_accepted(self):
        """PIN-only collector sessions send no Bearer token and must not get 401."""
        client = TestClient(self.app)
        with patch.object(settings, "GROQ_API_KEY", None):
            res = self._voice_upload(client)
        self.assertNotEqual(res.status_code, 401)
        self.assertEqual(res.status_code, 503)
        self.assertEqual(res.json()["error"]["code"], "VOICE_SERVICE_UNAVAILABLE")

    def test_valid_bearer_jwt_is_accepted(self):
        client = TestClient(self.app)
        token = create_access_token(
            subject=str(self.user_id),
            role="collector",
            extra_claims={"collector_id": "KC-C-7821"},
        )
        with patch.object(settings, "GROQ_API_KEY", None):
            res = self._voice_upload(
                client, headers={"Authorization": f"Bearer {token}"}
            )
        self.assertEqual(res.status_code, 503)
        self.assertEqual(res.json()["error"]["code"], "VOICE_SERVICE_UNAVAILABLE")

    def test_unrecognized_bearer_token_falls_back_to_anonymous(self):
        """A local/non-backend token must not 401 - it degrades to anon like lots/pickup."""
        client = TestClient(self.app)
        res = self._voice_upload(
            client, headers={"Authorization": "Bearer not-a-real-jwt"}
        )
        self.assertNotEqual(res.status_code, 401)
        self.assertEqual(res.status_code, 503)
        self.assertEqual(res.json()["error"]["code"], "VOICE_SERVICE_UNAVAILABLE")

    def test_expired_bearer_token_falls_back_to_anonymous(self):
        client = TestClient(self.app)
        expired = create_access_token(
            subject=str(self.user_id),
            role="collector",
            expires_delta=timedelta(minutes=-5),
        )
        res = self._voice_upload(
            client, headers={"Authorization": f"Bearer {expired}"}
        )
        self.assertNotEqual(res.status_code, 401)
        self.assertEqual(res.status_code, 503)
        self.assertEqual(res.json()["error"]["code"], "VOICE_SERVICE_UNAVAILABLE")

    def test_malformed_authorization_header_falls_back_to_anonymous(self):
        """A non-Bearer Authorization header is treated as no credentials at all."""
        client = TestClient(self.app)
        res = self._voice_upload(
            client, headers={"Authorization": "Token locally-generated-id"}
        )
        self.assertNotEqual(res.status_code, 401)
        self.assertEqual(res.status_code, 503)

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

    def test_api_key_whitespace_is_stripped_before_use(self):
        """A trailing newline in GROQ_API_KEY must not produce an illegal header."""
        self._override_auth()
        client = TestClient(self.app)

        mock_resp = MagicMock()
        mock_resp.status_code = 200
        mock_resp.json.return_value = {"text": "पाच किलो पीसीबी"}

        mock_client = AsyncMock()
        mock_client.__aenter__.return_value = mock_client
        mock_client.post.return_value = mock_resp

        with (
            patch.object(settings, "GROQ_API_KEY", "  gsk_dummy_key\n"),
            patch.object(settings, "GROQ_ENABLE_LLM_PARSER", False),
            patch("app.services.voice_service.httpx.AsyncClient", return_value=mock_client),
        ):
            res = client.post(
                "/api/v1/voice/parse-lot",
                files={"audio": ("lot.m4a", b"fake-m4a", "audio/mp4")},
            )

        self.assertEqual(res.status_code, 200)
        sent_headers = mock_client.post.call_args.kwargs["headers"]
        self.assertEqual(sent_headers["Authorization"], "Bearer gsk_dummy_key")

    def test_local_protocol_error_returns_503_without_leaking_key(self):
        """A malformed header raises before send; it must be logged, not leaked."""
        self._override_auth()
        client = TestClient(self.app)

        mock_client = AsyncMock()
        mock_client.__aenter__.return_value = mock_client
        mock_client.post.side_effect = httpx.LocalProtocolError(
            "Illegal header value b'Bearer gsk_secret_value\\n'"
        )

        with (
            patch.object(settings, "GROQ_API_KEY", "gsk_secret_value"),
            patch("app.services.voice_service.httpx.AsyncClient", return_value=mock_client),
            self.assertLogs("kabadiwala.voice", level="ERROR") as logs,
        ):
            res = client.post(
                "/api/v1/voice/parse-lot",
                files={"audio": ("lot.m4a", b"fake-m4a", "audio/mp4")},
            )

        self.assertEqual(res.status_code, 503)
        self.assertEqual(res.json()["error"]["code"], "VOICE_SERVICE_UNAVAILABLE")
        joined = " ".join(logs.output)
        self.assertNotIn("gsk_secret_value", joined)
        self.assertIn("REDACTED", joined)

    def test_groq_400_logs_status_and_body(self):
        """A non-200 from Groq must log the exact status code and error body."""
        self._override_auth()
        client = TestClient(self.app)

        mock_resp = MagicMock()
        mock_resp.status_code = 400
        mock_resp.text = '{"error":{"message":"model not found"}}'

        mock_client = AsyncMock()
        mock_client.__aenter__.return_value = mock_client
        mock_client.post.return_value = mock_resp

        with (
            patch.object(settings, "GROQ_API_KEY", "gsk_test_dummy"),
            patch("app.services.voice_service.httpx.AsyncClient", return_value=mock_client),
            self.assertLogs("kabadiwala.voice", level="ERROR") as logs,
        ):
            res = client.post(
                "/api/v1/voice/parse-lot",
                files={"audio": ("lot.m4a", b"fake-m4a", "audio/mp4")},
            )

        self.assertEqual(res.status_code, 400)
        joined = " ".join(logs.output)
        self.assertIn("status=400", joined)
        self.assertIn("model not found", joined)
        self.assertNotIn("gsk_test_dummy", joined)

    def _upload_with_transcript(self, client: TestClient, transcript: str):
        """POST a fake recording whose mocked Groq STT returns ``transcript``."""
        mock_resp = MagicMock()
        mock_resp.status_code = 200
        mock_resp.json.return_value = {"text": transcript}

        mock_client = AsyncMock()
        mock_client.__aenter__.return_value = mock_client
        mock_client.post.return_value = mock_resp

        with (
            patch.object(settings, "GROQ_API_KEY", "gsk_test_dummy"),
            patch.object(settings, "GROQ_ENABLE_LLM_PARSER", False),
            patch("app.services.voice_service.httpx.AsyncClient", return_value=mock_client),
        ):
            return client.post(
                "/api/v1/voice/parse-lot",
                data={"lang": "auto"},
                files={"audio": ("lot.m4a", b"fake-m4a-content", "audio/aac")},
            )

    def test_multi_item_batch_is_exposed_on_response(self):
        """English batch: 3 items with exact categories/weights, top-level intact."""
        self._override_auth()
        client = TestClient(self.app)
        res = self._upload_with_transcript(client, "plastic 2kg, magnet 1kg, crt 5kg")

        self.assertEqual(res.status_code, 200)
        body = res.json()
        self.assertEqual(
            [(i["category"], i["weight_kg"]) for i in body["items"]],
            [("Mixed Plastics", 2.0), ("Motors & Magnets", 1.0), ("CRT", 5.0)],
        )
        self.assertEqual(body["category"], "Mixed Plastics")
        self.assertEqual(body["weight_kg"], 2.0)
        self.assertEqual(body["status"], "success")
        self.assertIsNone(body["clarification_prompt"])
        self.assertTrue(body["requires_confirmation"])

    def test_multi_item_marathi_mixed_batch_on_response(self):
        self._override_auth()
        client = TestClient(self.app)
        res = self._upload_with_transcript(
            client, "प्लास्टिक 1 किलो, PCB 2 किलो, मैगनेट 2 किलो"
        )

        self.assertEqual(res.status_code, 200)
        body = res.json()
        self.assertEqual(
            [(i["category"], i["weight_kg"]) for i in body["items"]],
            [("Mixed Plastics", 1.0), ("PCB", 2.0), ("Motors & Magnets", 2.0)],
        )
        self.assertEqual(body["category"], "Mixed Plastics")
        self.assertEqual(body["weight_kg"], 1.0)
        self.assertIsNone(body["clarification_prompt"])

    def test_single_item_response_keeps_legacy_shape(self):
        self._override_auth()
        client = TestClient(self.app)
        res = self._upload_with_transcript(client, "अडीच किलो पीसीबी")

        self.assertEqual(res.status_code, 200)
        body = res.json()
        self.assertEqual(body["category"], "PCB")
        self.assertEqual(body["weight_kg"], 2.5)
        self.assertEqual(body["status"], "success")
        self.assertIsNone(body["clarification_prompt"])
        self.assertLessEqual(len(body["items"]), 1)
        if body["items"]:
            self.assertEqual(body["items"][0]["category"], "PCB")
            self.assertEqual(body["items"][0]["weight_kg"], 2.5)


if __name__ == "__main__":
    unittest.main()
