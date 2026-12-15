"""Async Groq STT & hybrid voice parsing service for Kabadiwala Connect."""

from __future__ import annotations

import asyncio
import json
import logging
import time
from pathlib import Path

import httpx
from fastapi import status
from pydantic import ValidationError

from app.core.config import settings
from app.core.errors import AppError
from app.schemas.voice import (
    CANONICAL_VOICE_CATEGORIES,
    LLMVoiceFallbackOutput,
    VoiceLotItem,
    VoiceLotParseResponse,
)
from app.services.voice_parser import parse_voice_transcript

logger = logging.getLogger("kabadiwala.voice")

GROQ_TRANSCRIPTIONS_URL = "https://api.groq.com/openai/v1/audio/transcriptions"
GROQ_CHAT_COMPLETIONS_URL = "https://api.groq.com/openai/v1/chat/completions"
MIN_LLM_BUDGET_SECONDS = 1.5
MAX_LOGGED_ERROR_BODY_CHARS = 500


def _groq_api_key() -> str:
    """Return the Groq key with stray whitespace removed.

    Secret managers on Render frequently store the value with a trailing
    newline. httpx encodes header values as latin-1 and rejects control
    characters, raising ``LocalProtocolError`` before the request is sent, so
    the key must be sanitised at the point of use as well as in config.
    """
    return (settings.GROQ_API_KEY or "").strip()


def _sanitize_for_log(text: str | None) -> str:
    """Truncate an upstream error body and redact the API key if echoed back."""
    body = (text or "").strip().replace("\n", " ")
    key = _groq_api_key()
    if key and key in body:
        body = body.replace(key, "***REDACTED***")
    if len(body) > MAX_LOGGED_ERROR_BODY_CHARS:
        body = body[:MAX_LOGGED_ERROR_BODY_CHARS] + "...[truncated]"
    return body


async def _transcribe_with_groq(
    *,
    temp_file_path: Path,
    filename: str,
    content_type: str,
    lang: str,
    timeout_seconds: float,
) -> str:
    api_key = _groq_api_key()
    if not api_key:
        raise AppError(
            code="VOICE_SERVICE_UNAVAILABLE",
            message="Voice transcription service is not configured.",
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
        )

    if not api_key.startswith("gsk_"):
        # Never log the value itself - only that its shape is unexpected.
        logger.error(
            "Groq STT aborted: GROQ_API_KEY has an unexpected format "
            "(len=%d, prefix=%r); expected an 'gsk_' prefixed key",
            len(api_key),
            api_key[:4],
        )

    data: dict[str, str] = {"model": settings.GROQ_STT_MODEL}
    if lang in {"mr", "hi", "en"}:
        data["language"] = lang

    headers = {"Authorization": f"Bearer {api_key}"}

    try:
        file_size = temp_file_path.stat().st_size
    except OSError:
        file_size = -1

    logger.info(
        "Groq STT request: model=%s lang=%s filename=%s content_type=%s bytes=%d timeout=%.1fs",
        settings.GROQ_STT_MODEL,
        data.get("language", "auto"),
        filename,
        content_type,
        file_size,
        timeout_seconds,
    )

    try:
        async with httpx.AsyncClient(timeout=timeout_seconds) as client:
            with temp_file_path.open("rb") as audio_fp:
                files = {"file": (filename, audio_fp, content_type)}
                response = await client.post(
                    GROQ_TRANSCRIPTIONS_URL,
                    headers=headers,
                    data=data,
                    files=files,
                )
    except httpx.LocalProtocolError as exc:
        # Raised before any bytes leave the process: malformed header value
        # (e.g. a newline inside GROQ_API_KEY) or an unusable URL.
        logger.error(
            "Groq STT local protocol error (config, not network): %s",
            _sanitize_for_log(str(exc)),
        )
        raise AppError(
            code="VOICE_SERVICE_UNAVAILABLE",
            message="Voice transcription service is misconfigured.",
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
        ) from exc
    except httpx.TimeoutException as exc:
        logger.warning(
            "Groq STT request timed out after %.1fs (model=%s)",
            timeout_seconds,
            settings.GROQ_STT_MODEL,
        )
        raise AppError(
            code="TRANSCRIPTION_TIMEOUT",
            message="Voice transcription timed out. Please try again.",
            status_code=status.HTTP_504_GATEWAY_TIMEOUT,
        ) from exc
    except httpx.RequestError as exc:
        logger.warning(
            "Groq STT network error: %s: %s",
            type(exc).__name__,
            _sanitize_for_log(str(exc)),
        )
        raise AppError(
            code="VOICE_SERVICE_UNAVAILABLE",
            message="Voice transcription service is temporarily unavailable.",
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
        ) from exc

    if response.status_code == status.HTTP_429_TOO_MANY_REQUESTS:
        logger.error(
            "Groq STT rate limited status=429 model=%s body=%s",
            settings.GROQ_STT_MODEL,
            _sanitize_for_log(response.text),
        )
        raise AppError(
            code="VOICE_RATE_LIMITED",
            message="Voice service rate limit exceeded. Please retry shortly.",
            status_code=status.HTTP_429_TOO_MANY_REQUESTS,
        )

    if response.status_code in {
        status.HTTP_400_BAD_REQUEST,
        status.HTTP_415_UNSUPPORTED_MEDIA_TYPE,
        status.HTTP_422_UNPROCESSABLE_ENTITY,
    }:
        logger.error(
            "Groq STT rejected the audio status=%s model=%s content_type=%s filename=%s body=%s",
            response.status_code,
            settings.GROQ_STT_MODEL,
            content_type,
            filename,
            _sanitize_for_log(response.text),
        )
        raise AppError(
            code="INVALID_AUDIO_FORMAT",
            message="Uploaded audio could not be decoded by the transcription service.",
            status_code=status.HTTP_400_BAD_REQUEST,
        )

    if response.status_code in {status.HTTP_401_UNAUTHORIZED, status.HTTP_403_FORBIDDEN}:
        logger.error(
            "Groq STT authentication rejected status=%s model=%s body=%s",
            response.status_code,
            settings.GROQ_STT_MODEL,
            _sanitize_for_log(response.text),
        )
        raise AppError(
            code="VOICE_SERVICE_UNAVAILABLE",
            message="Voice transcription service credentials are invalid.",
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
        )

    if response.status_code >= 500:
        logger.error(
            "Groq STT upstream failure status=%s model=%s body=%s",
            response.status_code,
            settings.GROQ_STT_MODEL,
            _sanitize_for_log(response.text),
        )
        raise AppError(
            code="VOICE_SERVICE_UNAVAILABLE",
            message="Voice transcription service is temporarily unavailable.",
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
        )

    if response.status_code != status.HTTP_200_OK:
        logger.error(
            "Groq STT unexpected status=%s model=%s body=%s",
            response.status_code,
            settings.GROQ_STT_MODEL,
            _sanitize_for_log(response.text),
        )
        raise AppError(
            code="TRANSCRIPTION_FAILED",
            message="Voice transcription failed.",
            status_code=status.HTTP_502_BAD_GATEWAY,
        )

    try:
        payload = response.json()
    except ValueError as exc:
        logger.error(
            "Groq STT returned non-JSON status=200 body=%s",
            _sanitize_for_log(response.text),
        )
        raise AppError(
            code="TRANSCRIPTION_FAILED",
            message="Invalid response received from transcription service.",
            status_code=status.HTTP_502_BAD_GATEWAY,
        ) from exc

    transcript = str(payload.get("text") or "").strip()
    if not transcript:
        logger.warning(
            "Groq STT returned an empty transcript (model=%s, keys=%s)",
            settings.GROQ_STT_MODEL,
            sorted(payload.keys()),
        )
    return transcript


async def _run_optional_llm_fallback(
    *,
    transcript: str,
    det_result: VoiceLotParseResponse,
    timeout_seconds: float,
) -> VoiceLotParseResponse:
    if not _groq_api_key() or not transcript.strip():
        return det_result

    system_prompt = (
        "Extract e-waste items from the user's speech transcript. "
        f"Allowed categories: {', '.join(CANONICAL_VOICE_CATEGORIES)}. "
        "If the speaker names several materials with several weights, return one entry per "
        "material in \"items\". Return strict JSON only: "
        '{"items": [{"category": string|null, "weight_kg": number|null, "confidence": number}], '
        '"category": string|null, "weight_kg": number|null, "clarification_prompt": string|null}. '
        "The top-level category/weight_kg must repeat the first item when items is non-empty. "
        "Never guess ambiguous categories (like generic TV/monitor) or prices per kg as weights."
    )
    headers = {
        "Authorization": f"Bearer {_groq_api_key()}",
        "Content-Type": "application/json",
    }
    body = {
        "model": settings.GROQ_PARSE_MODEL,
        "temperature": 0.0,
        "response_format": {"type": "json_object"},
        "messages": [
            {"role": "system", "content": system_prompt},
            {"role": "user", "content": transcript},
        ],
    }

    try:
        async with httpx.AsyncClient(timeout=timeout_seconds) as client:
            response = await client.post(GROQ_CHAT_COMPLETIONS_URL, headers=headers, json=body)
    except httpx.HTTPError as exc:
        # The deterministic result is already usable; degrade quietly but log
        # enough to diagnose a bad model id or malformed key.
        logger.warning(
            "Groq LLM parse call failed (%s): %s",
            type(exc).__name__,
            _sanitize_for_log(str(exc)),
        )
        return det_result

    if response.status_code != status.HTTP_200_OK:
        logger.error(
            "Groq LLM parse rejected status=%s model=%s body=%s",
            response.status_code,
            settings.GROQ_PARSE_MODEL,
            _sanitize_for_log(response.text),
        )
        return det_result

    try:
        raw_content = (
            response.json()
            .get("choices", [{}])[0]
            .get("message", {})
            .get("content", "{}")
        )
        parsed = LLMVoiceFallbackOutput.model_validate(json.loads(raw_content))
    except (ValueError, KeyError, IndexError, TypeError, ValidationError) as exc:
        logger.warning(
            "Groq LLM parse returned unusable JSON (model=%s): %s",
            settings.GROQ_PARSE_MODEL,
            type(exc).__name__,
        )
        return det_result

    # Never overwrite reliably extracted deterministic fields
    merged_category = det_result.category if det_result.category is not None else parsed.category
    merged_weight = det_result.weight_kg if det_result.weight_kg is not None else parsed.weight_kg

    # Batch view: only trust the LLM when it returned 2+ complete items and the
    # deterministic pass did not already resolve a reliable single item.
    llm_items = [
        VoiceLotItem(
            category=item.category,
            weight_kg=item.weight_kg,
            confidence="medium",
            raw_segment=(item.raw_segment or "").strip(),
        )
        for item in parsed.items
        if item.category is not None and item.weight_kg is not None and item.weight_kg > 0
    ]
    if len(llm_items) >= 2 and det_result.category is None:
        return VoiceLotParseResponse(
            transcript=det_result.transcript,
            category=llm_items[0].category,
            weight_kg=llm_items[0].weight_kg,
            confidence="medium",
            status="success",
            source="hybrid_llm",
            requires_confirmation=True,
            clarification_prompt=None,
            items=llm_items,
        )

    if merged_category is None and merged_weight is None:
        return det_result

    if merged_category is not None and merged_weight is not None:
        return VoiceLotParseResponse(
            transcript=det_result.transcript,
            category=merged_category,
            weight_kg=merged_weight,
            confidence="medium",
            status="success",
            source="hybrid_llm",
            requires_confirmation=True,
            clarification_prompt=None,
            items=det_result.items,
        )

    return VoiceLotParseResponse(
        transcript=det_result.transcript,
        category=merged_category,
        weight_kg=merged_weight,
        confidence="medium",
        status="partial",
        source="hybrid_llm",
        requires_confirmation=True,
        clarification_prompt=parsed.clarification_prompt or det_result.clarification_prompt,
        items=det_result.items,
    )


async def transcribe_and_parse_lot(
    *,
    temp_file_path: Path,
    filename: str,
    content_type: str,
    lang: str = "auto",
) -> VoiceLotParseResponse:
    """Transcribe audio via Groq and parse lot fields within the strict overall deadline."""
    deadline = float(settings.GROQ_TIMEOUT_SECONDS)

    async def _pipeline() -> VoiceLotParseResponse:
        started_at = time.monotonic()
        transcript = await _transcribe_with_groq(
            temp_file_path=temp_file_path,
            filename=filename,
            content_type=content_type,
            lang=lang,
            timeout_seconds=deadline,
        )
        result = parse_voice_transcript(transcript)

        elapsed = time.monotonic() - started_at
        remaining = deadline - elapsed
        if (
            settings.GROQ_ENABLE_LLM_PARSER
            and result.status != "success"
            and remaining > MIN_LLM_BUDGET_SECONDS
        ):
            result = await _run_optional_llm_fallback(
                transcript=transcript,
                det_result=result,
                timeout_seconds=remaining,
            )
        return result

    try:
        return await asyncio.wait_for(_pipeline(), timeout=deadline)
    except asyncio.TimeoutError as exc:
        logger.warning("Overall voice parsing deadline (%.1fs) exceeded", deadline)
        raise AppError(
            code="TRANSCRIPTION_TIMEOUT",
            message="Voice processing timed out. Please try again.",
            status_code=status.HTTP_504_GATEWAY_TIMEOUT,
        ) from exc
