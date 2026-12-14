"""Pydantic schemas for Hybrid Multilingual Voice-First Lot Intake."""

from typing import Literal

from pydantic import BaseModel, Field

CANONICAL_VOICE_CATEGORIES: tuple[str, ...] = (
    "PCB",
    "Cables",
    "Batteries",
    "LCD",
    "Motors & Magnets",
    "CRT",
    "Mixed Plastics",
    "Other",
)


class VoiceLotParseResponse(BaseModel):
    """Structured response returned by POST /api/v1/voice/parse-lot."""

    transcript: str
    category: str | None = None
    weight_kg: float | None = None
    confidence: Literal["high", "medium", "low"]
    status: Literal["success", "partial", "ambiguous", "failed"]
    source: Literal["deterministic", "hybrid_llm"] = "deterministic"
    requires_confirmation: bool = True
    clarification_prompt: str | None = None


class LLMVoiceFallbackOutput(BaseModel):
    """Strict schema validating optional LLM fallback JSON output."""

    category: Literal[
        "PCB",
        "Cables",
        "Batteries",
        "LCD",
        "Motors & Magnets",
        "CRT",
        "Mixed Plastics",
        "Other",
    ] | None = None
    weight_kg: float | None = Field(default=None, gt=0.0, le=10000.0)
    clarification_prompt: str | None = None
