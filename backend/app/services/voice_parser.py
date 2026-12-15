"""Deterministic-first multilingual transcript parser for voice lot intake.

Supports Marathi, Hindi, English, and Romanized Hinglish/Marathlish transcripts
with zero side effects and strict financial/ambiguity safeguards.
"""

from __future__ import annotations

import math
import re
import unicodedata
from dataclasses import dataclass

from app.schemas.voice import VoiceLotItem, VoiceLotParseResponse

MAX_VALID_WEIGHT_KG = 10000.0

_DEVANAGARI_DIGITS = str.maketrans("०१२३४५६७८९", "0123456789")

# Word -> numeric value (ordered longest-first when compiling regex)
_NUMBER_WORDS: dict[str, float] = {
    # Marathi / Hindi / English / Romanized
    "zero": 0,
    "shunya": 0,
    "शून्य": 0,
    "one": 1,
    "ek": 1,
    "एक": 1,
    "two": 2,
    "don": 2,
    "do": 2,
    "दोन": 2,
    "दो": 2,
    "three": 3,
    "teen": 3,
    "तीन": 3,
    "four": 4,
    "char": 4,
    "chaar": 4,
    "चार": 4,
    "five": 5,
    "paach": 5,
    "panch": 5,
    "पाच": 5,
    "पांच": 5,
    "पाँच": 5,
    "six": 6,
    "saha": 6,
    "chhah": 6,
    "che": 6,
    "सहा": 6,
    "छह": 6,
    "छे": 6,
    "seven": 7,
    "saat": 7,
    "सात": 7,
    "eight": 8,
    "aath": 8,
    "आठ": 8,
    "nine": 9,
    "nau": 9,
    "नऊ": 9,
    "नौ": 9,
    "ten": 10,
    "daha": 10,
    "das": 10,
    "दहा": 10,
    "दस": 10,
    "eleven": 11,
    "अकरा": 11,
    "ग्यारह": 11,
    "twelve": 12,
    "बारा": 12,
    "बारह": 12,
    "thirteen": 13,
    "तेरा": 13,
    "तेरह": 13,
    "fourteen": 14,
    "चौदा": 14,
    "चौदह": 14,
    "fifteen": 15,
    "pandhra": 15,
    "पंधरा": 15,
    "पंद्रह": 15,
    "पन्द्रह": 15,
    "sixteen": 16,
    "सोळा": 16,
    "सोलह": 16,
    "seventeen": 17,
    "सतरा": 17,
    "सत्रह": 17,
    "eighteen": 18,
    "अठरा": 18,
    "अठारह": 18,
    "nineteen": 19,
    "एकोणीस": 19,
    "उन्नीस": 19,
    "twenty five": 25,
    "twenty-five": 25,
    "पंचवीस": 25,
    "पच्चीस": 25,
    "twenty": 20,
    "bees": 20,
    "vees": 20,
    "वीस": 20,
    "बीस": 20,
    "thirty five": 35,
    "thirty-five": 35,
    "पस्तीस": 35,
    "पैंतीस": 35,
    "thirty": 30,
    "tees": 30,
    "तीस": 30,
    "forty five": 45,
    "forty-five": 45,
    "पंचेचाळीस": 45,
    "पैंतालीस": 45,
    "forty": 40,
    "chalis": 40,
    "चाळीस": 40,
    "चालीस": 40,
    "fifty": 50,
    "pannas": 50,
    "pachas": 50,
    "पन्नास": 50,
    "पचास": 50,
    "sixty": 60,
    "saath": 60,
    "साठ": 60,
    "seventy five": 75,
    "seventy-five": 75,
    "पंच्याहत्तर": 75,
    "पचहत्तर": 75,
    "seventy": 70,
    "sattar": 70,
    "सत्तर": 70,
    "eighty": 80,
    "ऐंशी": 80,
    "अस्सी": 80,
    "ninety": 90,
    "नव्वद": 90,
    "नब्बे": 90,
    "one hundred": 100,
    "hundred": 100,
    "shambhar": 100,
    "sau": 100,
    "शंभर": 100,
    "सौ": 100,
    "दीडशे": 150,
    "डेढ़ सौ": 150,
    "डेढ सौ": 150,
    "two hundred fifty": 250,
    "अडीचशे": 250,
    "ढाई सौ": 250,
    "two hundred": 200,
    "दोनशे": 200,
    "दो सौ": 200,
    "three hundred": 300,
    "तीनशे": 300,
    "तीन सौ": 300,
    "four hundred": 400,
    "चारशे": 400,
    "चार सौ": 400,
    "five hundred": 500,
    "पाचशे": 500,
    "पाँच सौ": 500,
    "पांच सौ": 500,
    "six hundred": 600,
    "सहाशे": 600,
    "छह सौ": 600,
    "seven hundred": 700,
    "सातशे": 700,
    "सात सौ": 700,
    "eight hundred": 800,
    "आठशे": 800,
    "आठ सौ": 800,
    "nine hundred": 900,
    "नऊशे": 900,
    "नौ सौ": 900,
    "one thousand": 1000,
    "thousand": 1000,
    "एक हजार": 1000,
    "हजार": 1000,
}

_STANDALONE_FRACTIONS: dict[str, float] = {
    "पाव": 0.25,
    "अर्धा": 0.5,
    "अर्धी": 0.5,
    "आधा": 0.5,
    "half": 0.5,
    "पाऊण": 0.75,
    "पौना": 0.75,
    "सव्वा": 1.25,
    "सवा": 1.25,
    "savva": 1.25,
    "sava": 1.25,
    "दीड": 1.5,
    "डेढ़": 1.5,
    "डेढ": 1.5,
    "अडीच": 2.5,
    "ढाई": 2.5,
}

_COMPOUND_MODIFIERS: dict[str, float] = {
    "सव्वा": 0.25,
    "सवा": 0.25,
    "savva": 0.25,
    "sava": 0.25,
    "साडे": 0.5,
    "साढ़े": 0.5,
    "साढे": 0.5,
    "sade": 0.5,
    "sadhe": 0.5,
    "पावणे": -0.25,
    "पौने": -0.25,
    "pavne": -0.25,
    "paune": -0.25,
}

_KG_UNITS = (
    "किलोग्रॅम",
    "किलोग्राम",
    "किलो",
    "kilograms",
    "kilogram",
    "kilos",
    "kilo",
    "kgs",
    "kg",
)
_GRAM_UNITS = ("ग्रॅम", "ग्राम", "grams", "gram", "gms", "gm", "g")
_ALL_WEIGHT_UNITS = _KG_UNITS + _GRAM_UNITS

_CURRENCY_MARKERS = (
    "रुपये",
    "रुपया",
    "रु",
    "rupees",
    "rupee",
    "rs",
    "inr",
    "₹",
    "bucks",
    "rate",
    "price",
    "भाव",
    "दर",
    "per",
    "/",
)

_CONTRADICTION_MARKERS = ("नाही", "नही", "नहीं", "किंवा", "या", "instead", "or")

# Category keyword mapping (specific phrases first; never guess generic terms)
_CATEGORY_KEYWORDS: tuple[tuple[str, tuple[str, ...]], ...] = (
    (
        "PCB",
        (
            "circuit board",
            "सर्किट बोर्ड",
            "मदरबोर्ड",
            "motherboard",
            "पीसीबी",
            "सर्किट",
            "pcb",
        ),
    ),
    (
        "Cables",
        (
            "केबल्स",
            "केबल",
            "वायर्स",
            "वायर",
            "तार",
            "cables",
            "cable",
            "wires",
            "wire",
        ),
    ),
    (
        "Batteries",
        (
            "बॅटऱ्या",
            "बॅटरी",
            "बैटरी",
            "बैटरीज़",
            "सेल",
            "batteries",
            "battery",
        ),
    ),
    (
        "LCD",
        (
            "led monitor",
            "led tv",
            "एलसीडी",
            "lcd",
        ),
    ),
    (
        "Motors & Magnets",
        (
            "मोटर्स",
            "मोटर",
            "चुंबक",
            "मॅग्नेट",
            "मैगनेट",
            "मैग्नेट",
            "मैगनेट्स",
            "motors",
            "motor",
            "magnets",
            "magnet",
        ),
    ),
    (
        "CRT",
        (
            "डब्बा टीव्ही",
            "डब्बा टीवी",
            "tube tv",
            "सीआरटी",
            "crt",
        ),
    ),
    (
        "Mixed Plastics",
        (
            "प्लास्टिक",
            "plastics",
            "plastic",
        ),
    ),
    (
        "Other",
        (
            "इतर",
            "अन्य",
            "other",
            "misc",
        ),
    ),
)

_AMBIGUOUS_DISPLAY_TERMS = (
    "जुना टीव्ही",
    "जुना टीवी",
    "पुराना टीवी",
    "old tv",
    "टीव्ही",
    "टीवी",
    "tv",
    "मॉनिटर",
    "monitor",
    "स्क्रीन",
    "screen",
)


@dataclass
class _WeightExtraction:
    weight_kg: float | None
    ambiguous: bool
    invalid_reason: str | None


def _token_boundary_pattern(phrases: tuple[str, ...] | list[str]) -> re.Pattern[str]:
    sorted_phrases = sorted(phrases, key=len, reverse=True)
    joined = "|".join(re.escape(p) for p in sorted_phrases)
    return re.compile(rf"(?:(?<=^)|(?<=\s))(?:{joined})(?=\s|$)")


def _normalize_text(raw: str) -> str:
    text = unicodedata.normalize("NFC", raw).lower()
    text = text.translate(_DEVANAGARI_DIGITS)

    # Preserve slash in price-per-unit like 500/kg as " / "
    text = text.replace("/", " / ")
    text = text.replace("₹", " ₹ ")

    # Normalize negative words to "-" before stripping punctuation
    text = re.sub(r"(?:(?<=^)|(?<=\s))(?:उणे|माइनस|minus)(?=\s|$)", "-", text)

    # Replace general punctuation while preserving "-" and "."
    text = re.sub(r"[।,?!;:\"'()\[\]{}]+", " ", text)
    # Strip trailing/standalone dots that are not part of a decimal number
    text = re.sub(r"(?<!\d)\.(?!\d)", " ", text)
    text = re.sub(r"(?<=\d)\.(?!\d)", " ", text)
    # Collapse spaces after a standalone negative sign before a number/word: "- 5" -> "-5"
    text = re.sub(r"(?:(?<=^)|(?<=\s))-\s+(?=\S)", "-", text)

    text = re.sub(r"\s+", " ", text).strip()
    return text


def _normalize_numbers(text: str) -> str:
    # Build number-token regex (digits OR known number words)
    word_alts = "|".join(
        re.escape(w) for w in sorted(_NUMBER_WORDS.keys(), key=len, reverse=True)
    )
    num_token_pat = rf"(?:\d+(?:\.\d+)?|{word_alts})"

    # 1. Compound modifiers BEFORE individual number words:
    #    e.g., "सव्वा दोन" -> "2.25", "साडे तीन" -> "3.5", "पावणे तीन" -> "2.75"
    mod_alts = "|".join(
        re.escape(m) for m in sorted(_COMPOUND_MODIFIERS.keys(), key=len, reverse=True)
    )
    compound_re = re.compile(
        rf"(?:(?<=^)|(?<=\s))(?P<mod>{mod_alts})\s+(?P<base>{num_token_pat})(?=\s|$)"
    )

    def _replace_compound(match: re.Match[str]) -> str:
        mod_val = _COMPOUND_MODIFIERS[match.group("mod")]
        base_str = match.group("base")
        base_val = _NUMBER_WORDS.get(base_str)
        if base_val is None:
            base_val = float(base_str)
        total = base_val + mod_val
        return f"{total:g}"

    text = compound_re.sub(_replace_compound, text)

    # 2. Standalone fractions (e.g., "पाव किलो" -> "0.25 किलो", "दीड" -> "1.5")
    frac_alts = "|".join(
        re.escape(f) for f in sorted(_STANDALONE_FRACTIONS.keys(), key=len, reverse=True)
    )
    frac_re = re.compile(rf"(?:(?<=^)|(?<=\s))(?P<frac>{frac_alts})(?=\s|$)")
    text = frac_re.sub(lambda m: f"{_STANDALONE_FRACTIONS[m.group('frac')]:g}", text)

    # 3. Individual number words (e.g., "पाचशे" -> "500", "वीस" -> "20")
    # Also support negative sign directly attached to a number word, e.g., "-पाच"
    word_re = re.compile(rf"(?:(?<=^)|(?<=\s))(?P<neg>-)?(?P<word>{word_alts})(?=\s|$)")

    def _replace_word(match: re.Match[str]) -> str:
        neg = match.group("neg") or ""
        val = _NUMBER_WORDS[match.group("word")]
        return f"{neg}{val:g}"

    text = word_re.sub(_replace_word, text)
    text = re.sub(r"\s+", " ", text).strip()
    return text


def _extract_weight(norm_text: str) -> _WeightExtraction:
    unit_alts = "|".join(
        re.escape(u) for u in sorted(_ALL_WEIGHT_UNITS, key=len, reverse=True)
    )
    weight_re = re.compile(
        rf"(?:(?<=^)|(?<=\s))(?P<neg>-)?(?P<num>\d+(?:\.\d+)?)\s*(?P<unit>{unit_alts})(?=\s|$)"
    )

    valid_weights: list[float] = []
    invalid_reason: str | None = None
    contradiction_detected = False

    for match in weight_re.finditer(norm_text):
        prefix = norm_text[: match.start()].strip()
        prefix_tokens = prefix.split() if prefix else []
        recent_tokens = prefix_tokens[-3:]

        # Financial protection: if preceded by currency/rate markers, skip as price/kg
        if any(tok in _CURRENCY_MARKERS for tok in recent_tokens):
            continue

        # Contradiction/correction check: e.g. "20 नाही 30 किलो"
        if len(prefix_tokens) >= 2:
            if prefix_tokens[-1] in _CONTRADICTION_MARKERS and re.fullmatch(
                r"-?\d+(?:\.\d+)?", prefix_tokens[-2]
            ):
                contradiction_detected = True

        neg = match.group("neg") is not None
        raw_num = float(match.group("num"))
        unit = match.group("unit")

        if unit in _GRAM_UNITS:
            value_kg = round(raw_num / 1000.0, 4)
        else:
            value_kg = round(raw_num, 4)

        if neg or value_kg <= 0 or not math.isfinite(value_kg) or value_kg > MAX_VALID_WEIGHT_KG:
            invalid_reason = (
                "Weight must be a positive number up to 10,000 kg."
            )
            continue

        valid_weights.append(value_kg)

    if contradiction_detected or len(set(valid_weights)) > 1:
        return _WeightExtraction(weight_kg=None, ambiguous=True, invalid_reason=None)

    if invalid_reason and not valid_weights:
        return _WeightExtraction(weight_kg=None, ambiguous=False, invalid_reason=invalid_reason)

    if len(valid_weights) == 1:
        return _WeightExtraction(weight_kg=valid_weights[0], ambiguous=False, invalid_reason=None)

    return _WeightExtraction(weight_kg=None, ambiguous=False, invalid_reason=None)


def _extract_category(norm_text: str) -> tuple[str | None, bool]:
    matched_categories: list[str] = []

    for canonical, keywords in _CATEGORY_KEYWORDS:
        pat = _token_boundary_pattern(keywords)
        if pat.search(norm_text):
            matched_categories.append(canonical)

    if len(matched_categories) > 1:
        return None, True

    if len(matched_categories) == 1:
        return matched_categories[0], False

    # Check if an ambiguous generic TV/display term was spoken without CRT/LCD
    display_pat = _token_boundary_pattern(_AMBIGUOUS_DISPLAY_TERMS)
    if display_pat.search(norm_text):
        return None, True

    return None, False


_CLAUSE_SPLIT_PATTERN = re.compile(
    r"\s*(?:[,;।]|\band\b|\bplus\b|"
    r"(?:(?<=^)|(?<=\s))(?:आणि|आणी|व|और|तथा)(?=\s|$))\s*",
    re.IGNORECASE,
)


def _split_clauses(raw_text: str) -> list[str]:
    """Split a multi-item utterance on commas, 'and'/'plus' and Marathi/Hindi conjunctions."""
    parts = [part.strip() for part in _CLAUSE_SPLIT_PATTERN.split(raw_text)]
    return [part for part in parts if part] or [raw_text.strip()]


def _split_material_weight_pairs(norm_text: str) -> list[str]:
    """Split one clause holding several '<material> <weight>' pairs and no separator.

    Only splits when at least two *distinct* canonical categories are present, so
    a normal single-item sentence is always returned untouched.
    """
    first_position: dict[str, int] = {}
    for canonical, keywords in _CATEGORY_KEYWORDS:
        match = _token_boundary_pattern(keywords).search(norm_text)
        if match is not None:
            first_position.setdefault(canonical, match.start())

    if len(first_position) < 2:
        return [norm_text]

    boundaries = sorted(set(first_position.values()))
    boundaries[0] = 0  # keep any leading weight with the first item

    segments: list[str] = []
    for index, start in enumerate(boundaries):
        end = boundaries[index + 1] if index + 1 < len(boundaries) else len(norm_text)
        segment = norm_text[start:end].strip()
        if segment:
            segments.append(segment)
    return segments or [norm_text]


def _clause_segments(clause_raw: str) -> list[str]:
    """Expand one raw clause into one or more independently parseable segments."""
    norm_text = _normalize_numbers(_normalize_text(clause_raw))
    segments = _split_material_weight_pairs(norm_text)
    return segments if len(segments) > 1 else [clause_raw]


def _extract_multi_items(clauses: list[str]) -> list[VoiceLotItem]:
    """Parse each clause/segment independently, keeping only complete items."""
    items: list[VoiceLotItem] = []
    for clause in clauses:
        for segment in _clause_segments(clause):
            segment = segment.strip()
            if not segment:
                continue
            parsed = _parse_single_text(segment)
            if (
                parsed.category is not None
                and parsed.weight_kg is not None
                and parsed.weight_kg > 0
            ):
                items.append(
                    VoiceLotItem(
                        category=parsed.category,
                        weight_kg=parsed.weight_kg,
                        confidence=parsed.confidence,
                        raw_segment=segment,
                    )
                )
    return items


def _parse_single_text(cleaned_raw: str) -> VoiceLotParseResponse:
    """Parse exactly one item from a transcript using the deterministic rules."""
    norm_text = _normalize_text(cleaned_raw)
    norm_text = _normalize_numbers(norm_text)

    category, category_ambiguous = _extract_category(norm_text)
    weight_info = _extract_weight(norm_text)
    weight_kg = weight_info.weight_kg

    # Multiple distinct categories invalidate any single weight assignment
    if category_ambiguous and category is None and not _token_boundary_pattern(_AMBIGUOUS_DISPLAY_TERMS).search(norm_text):
        weight_kg = None

    if category_ambiguous or weight_info.ambiguous:
        if category_ambiguous and weight_info.ambiguous:
            prompt = "Multiple categories and conflicting weights detected. Please state one category and one weight."
        elif category_ambiguous:
            prompt = (
                "Category is ambiguous (e.g., specify CRT vs LCD, or one category at a time)."
            )
        else:
            prompt = "Conflicting weights detected. Please confirm the exact weight in kg."

        return VoiceLotParseResponse(
            transcript=cleaned_raw,
            category=category,
            weight_kg=weight_kg,
            confidence="low",
            status="ambiguous",
            source="deterministic",
            requires_confirmation=True,
            clarification_prompt=prompt,
        )

    if weight_info.invalid_reason:
        return VoiceLotParseResponse(
            transcript=cleaned_raw,
            category=category,
            weight_kg=None,
            confidence="low",
            status="partial",
            source="deterministic",
            requires_confirmation=True,
            clarification_prompt=weight_info.invalid_reason,
        )

    if category is not None and weight_kg is not None:
        return VoiceLotParseResponse(
            transcript=cleaned_raw,
            category=category,
            weight_kg=weight_kg,
            confidence="high",
            status="success",
            source="deterministic",
            requires_confirmation=True,
            clarification_prompt=None,
        )

    if category is not None or weight_kg is not None:
        missing = "weight in kg" if category is not None else "e-waste category"
        return VoiceLotParseResponse(
            transcript=cleaned_raw,
            category=category,
            weight_kg=weight_kg,
            confidence="medium",
            status="partial",
            source="deterministic",
            requires_confirmation=True,
            clarification_prompt=f"Please specify the {missing}.",
        )

    return VoiceLotParseResponse(
        transcript=cleaned_raw,
        category=None,
        weight_kg=None,
        confidence="low",
        status="failed",
        source="deterministic",
        requires_confirmation=True,
        clarification_prompt="Could not identify e-waste category or weight. Please try again.",
    )


def parse_voice_transcript(transcript: str) -> VoiceLotParseResponse:
    """Deterministically parse a multilingual voice transcript into lot fields.

    Backward compatible: the top-level ``category``/``weight_kg``/``status``
    fields behave exactly as before for single-item utterances. A new additive
    ``items`` list carries the batch view when the collector clearly speaks
    several material + weight pairs in one recording.
    """
    cleaned_raw = unicodedata.normalize("NFC", transcript or "").strip()
    if not cleaned_raw:
        return VoiceLotParseResponse(
            transcript="",
            category=None,
            weight_kg=None,
            confidence="low",
            status="failed",
            source="deterministic",
            requires_confirmation=True,
            clarification_prompt="Could not hear any speech. Please speak the item and weight clearly.",
            items=[],
        )

    clauses = _split_clauses(cleaned_raw)
    items = _extract_multi_items(clauses)
    if len(items) >= 2:
        first = items[0]
        return VoiceLotParseResponse(
            transcript=cleaned_raw,
            category=first.category,
            weight_kg=first.weight_kg,
            confidence="high",
            status="success",
            source="deterministic",
            requires_confirmation=True,
            clarification_prompt=None,
            items=items,
        )

    # Fewer than two complete items: keep the original single-item behaviour and
    # expose at most one item, so incomplete batches are never half-applied.
    result = _parse_single_text(cleaned_raw)
    if result.category is not None and result.weight_kg is not None:
        result.items = [
            VoiceLotItem(
                category=result.category,
                weight_kg=result.weight_kg,
                confidence=result.confidence,
                raw_segment=cleaned_raw,
            )
        ]
    return result
