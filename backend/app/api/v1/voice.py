"""Voice-First Lot Intake API router."""

from __future__ import annotations

import tempfile
from pathlib import Path
from typing import Annotated

from fastapi import APIRouter, Depends, File, Form, UploadFile, status

from app.api.deps import get_optional_current_user
from app.core.errors import AppError
from app.models.schema import User
from app.schemas.voice import VoiceLotParseResponse
from app.services.voice_service import transcribe_and_parse_lot

router = APIRouter(prefix="/voice", tags=["Voice Lot Intake"])

MAX_AUDIO_BYTES = 5 * 1024 * 1024  # 5 MB
CHUNK_SIZE_BYTES = 64 * 1024  # 64 KB bounded stream chunks

ALLOWED_EXTENSIONS = {".m4a", ".wav", ".webm", ".mp3"}
ALLOWED_MIME_TYPES = {
    "audio/mp4",
    "audio/m4a",
    "audio/aac",
    "audio/x-m4a",
    "audio/wav",
    "audio/x-wav",
    "audio/wave",
    "audio/webm",
    "audio/mpeg",
    "audio/mp3",
}
ALLOWED_LANGUAGES = {"mr", "hi", "en", "auto"}

_EXT_DEFAULT_MIME = {
    ".m4a": "audio/mp4",
    ".wav": "audio/wav",
    ".webm": "audio/webm",
    ".mp3": "audio/mpeg",
}


def _validate_audio_metadata(filename: str | None, content_type: str | None) -> tuple[str, str, str]:
    safe_name = Path(filename or "recording.m4a").name
    ext = Path(safe_name).suffix.lower()
    raw_mime = (content_type or "").split(";")[0].strip().lower()

    if ext and ext not in ALLOWED_EXTENSIONS:
        raise AppError(
            code="INVALID_AUDIO_FORMAT",
            message="Unsupported audio file extension. Allowed: .m4a, .wav, .webm, .mp3.",
            status_code=status.HTTP_400_BAD_REQUEST,
        )

    if raw_mime and raw_mime != "application/octet-stream" and raw_mime not in ALLOWED_MIME_TYPES:
        raise AppError(
            code="INVALID_AUDIO_FORMAT",
            message="Unsupported audio MIME type.",
            status_code=status.HTTP_400_BAD_REQUEST,
        )

    if not ext and (not raw_mime or raw_mime == "application/octet-stream"):
        raise AppError(
            code="INVALID_AUDIO_FORMAT",
            message="Audio file extension or valid audio MIME type is required.",
            status_code=status.HTTP_400_BAD_REQUEST,
        )

    resolved_ext = ext or ".m4a"
    resolved_mime = (
        raw_mime
        if raw_mime and raw_mime != "application/octet-stream"
        else _EXT_DEFAULT_MIME.get(resolved_ext, "audio/mp4")
    )
    return safe_name, resolved_ext, resolved_mime


@router.post(
    "/parse-lot",
    response_model=VoiceLotParseResponse,
    summary="Transcribe and parse multilingual voice lot intake",
)
async def parse_voice_lot(
    current_user: Annotated[User | None, Depends(get_optional_current_user)] = None,
    audio: UploadFile = File(..., description="Audio recording (.m4a, .wav, .webm, .mp3, max 5 MB)"),
    lang: str = Form("auto", description="Language hint: mr, hi, en, or auto"),
) -> VoiceLotParseResponse:
    """Transcribe a collector voice recording and extract lot category and weight.

    Authentication matches ``/lots`` and ``/pickup`` exactly: a valid Bearer JWT
    is validated and attributed to the caller, while a collector app session
    that has not obtained a backend JWT yet is still accepted (the 5 MB upload
    cap, 8-second transcription deadline and per-caller rate limiting still
    apply). An unrecognized, malformed or expired Bearer token falls back to an
    anonymous request instead of raising ``401``.
    """
    _ = current_user
    normalized_lang = (lang or "auto").strip().lower()
    if normalized_lang not in ALLOWED_LANGUAGES:
        raise AppError(
            code="INVALID_LANGUAGE",
            message="Unsupported language hint. Allowed: mr, hi, en, auto.",
            status_code=status.HTTP_400_BAD_REQUEST,
        )

    safe_name, resolved_ext, resolved_mime = _validate_audio_metadata(
        audio.filename, audio.content_type
    )

    temp_path: Path | None = None
    try:
        total_bytes = 0
        with tempfile.NamedTemporaryFile(
            prefix="kc_voice_",
            suffix=resolved_ext,
            delete=False,
        ) as tmp_file:
            temp_path = Path(tmp_file.name)
            while True:
                chunk = await audio.read(CHUNK_SIZE_BYTES)
                if not chunk:
                    break
                total_bytes += len(chunk)
                if total_bytes > MAX_AUDIO_BYTES:
                    raise AppError(
                        code="FILE_TOO_LARGE",
                        message="Audio file exceeds the 5 MB upload limit.",
                        status_code=status.HTTP_413_REQUEST_ENTITY_TOO_LARGE,
                    )
                tmp_file.write(chunk)

        if total_bytes == 0:
            raise AppError(
                code="EMPTY_AUDIO",
                message="Uploaded audio file is empty.",
                status_code=status.HTTP_400_BAD_REQUEST,
            )

        return await transcribe_and_parse_lot(
            temp_file_path=temp_path,
            filename=safe_name,
            content_type=resolved_mime,
            lang=normalized_lang,
        )
    finally:
        await audio.close()
        if temp_path is not None:
            temp_path.unlink(missing_ok=True)
