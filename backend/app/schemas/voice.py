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


class VoiceLotItem(BaseModel):
    """One item of a multi-item (batched) voice lot transcript."""

    category: str
    weight_kg: float
    confidence: Literal["high", "medium", "low"] = "high"
    raw_segment: str = ""


class VoiceLotParseResponse(BaseModel):
    """Structured response returned by POST /api/v1/voice/parse-lot.

    The top-level ``category``/``weight_kg`` fields keep their original
    single-item meaning so existing clients are unaffected. ``items`` is an
    additive, backward-compatible batch view: it holds 0 or 1 element for a
    normal single-item utterance, and 2+ elements only when the collector
    clearly spoke several material + weight pairs.
    """

    transcript: str
    category: str | None = None
    weight_kg: float | None = None
    confidence: Literal["high", "medium", "low"]
    status: Literal["success", "partial", "ambiguous", "failed"]
    source: Literal["deterministic", "hybrid_llm"] = "deterministic"
    requires_confirmation: bool = True
    clarification_prompt: str | None = None
    items: list[VoiceLotItem] = Field(default_factory=list)


class LLMVoiceItem(BaseModel):
    """One item as returned by the LLM fallback (confidence is a float here)."""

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
    confidence: float | None = None
    raw_segment: str | None = None


class LLMVoiceFallbackOutput(BaseModel):
    """Strict schema validating optional LLM fallback JSON output."""

    items: list[LLMVoiceItem] = Field(default_factory=list)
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
