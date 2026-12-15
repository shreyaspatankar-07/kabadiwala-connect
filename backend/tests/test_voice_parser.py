"""Unit tests for deterministic multilingual voice transcript parser."""

import sys
import unittest
from pathlib import Path

BACKEND_DIR = Path(__file__).resolve().parents[1]
if str(BACKEND_DIR) not in sys.path:
    sys.path.insert(0, str(BACKEND_DIR))

from app.services.voice_parser import parse_voice_transcript


class TestVoiceParser(unittest.TestCase):
    def test_devanagari_digits_and_decimals(self):
        res = parse_voice_transcript("२०.५ किलो पीसीबी")
        self.assertEqual(res.status, "success")
        self.assertEqual(res.category, "PCB")
        self.assertEqual(res.weight_kg, 20.5)
        self.assertEqual(res.confidence, "high")
        self.assertEqual(res.source, "deterministic")
        self.assertTrue(res.requires_confirmation)
        self.assertIsNone(res.clarification_prompt)

    def test_compound_and_fractional_quantities(self):
        cases = [
            ("पाव किलो केबल", "Cables", 0.25),
            ("अर्धा किलो बॅटरी", "Batteries", 0.5),
            ("आधा किलो बैटरी", "Batteries", 0.5),
            ("half kg battery", "Batteries", 0.5),
            ("पाऊण किलो पीसीबी", "PCB", 0.75),
            ("सव्वा किलो पीसीबी", "PCB", 1.25),
            ("सवा किलो पीसीबी", "PCB", 1.25),
            ("दीड किलो वायर", "Cables", 1.5),
            ("डेढ़ किलो वायर", "Cables", 1.5),
            ("अडीच किलो मोटर", "Motors & Magnets", 2.5),
            ("ढाई किलो मोटर", "Motors & Magnets", 2.5),
            ("सव्वा दोन किलो पीसीबी", "PCB", 2.25),
            ("साडे तीन किलो केबल", "Cables", 3.5),
            ("साढ़े पाँच किलो बैटरी", "Batteries", 5.5),
            ("पावणे तीन किलो पीसीबी", "PCB", 2.75),
            ("पौने तीन किलो पीसीबी", "PCB", 2.75),
            ("पाचशे ग्राम पीसीबी", "PCB", 0.5),
            ("bees kilo pcb", "PCB", 20.0),
        ]
        for transcript, expected_cat, expected_weight in cases:
            with self.subTest(transcript=transcript):
                res = parse_voice_transcript(transcript)
                self.assertEqual(res.status, "success")
                self.assertEqual(res.category, expected_cat)
                self.assertAlmostEqual(res.weight_kg, expected_weight, places=3)

    def test_financial_protection_and_non_weights(self):
        price_per_kg = parse_voice_transcript("५०० रुपये किलो पीसीबी")
        self.assertEqual(price_per_kg.category, "PCB")
        self.assertIsNone(price_per_kg.weight_kg)
        self.assertEqual(price_per_kg.status, "partial")

        with_total_price = parse_voice_transcript("२० किलो पीसीबी, ५०० रुपये")
        self.assertEqual(with_total_price.category, "PCB")
        self.assertEqual(with_total_price.weight_kg, 20.0)
        self.assertEqual(with_total_price.status, "success")

        item_count = parse_voice_transcript("दोन मोबाईल")
        self.assertIsNone(item_count.weight_kg)

    def test_negative_and_zero_weights_rejected(self):
        for transcript in ["उणे पाच किलो पीसीबी", "-5 kg pcb", "0 kg pcb"]:
            with self.subTest(transcript=transcript):
                res = parse_voice_transcript(transcript)
                self.assertIsNone(res.weight_kg)
                self.assertNotEqual(res.status, "success")

    def test_conservative_category_matching(self):
        # Generic board, cabinet, mix should NOT map
        self.assertIsNone(parse_voice_transcript("10 kg board").category)
        self.assertIsNone(parse_voice_transcript("10 kg cabinet").category)
        self.assertIsNone(parse_voice_transcript("10 kg मिक्स").category)

        # Generic TV / monitor / old tv -> ambiguous
        for term in ["टीव्ही", "tv", "जुना टीव्ही", "old tv", "monitor", "screen"]:
            with self.subTest(term=term):
                res = parse_voice_transcript(f"10 kg {term}")
                self.assertIsNone(res.category)
                self.assertEqual(res.status, "ambiguous")

        # Specific display terms
        self.assertEqual(parse_voice_transcript("10 kg एलसीडी").category, "LCD")
        self.assertEqual(parse_voice_transcript("10 kg डब्बा टीव्ही").category, "CRT")
        self.assertEqual(parse_voice_transcript("10 kg प्लास्टिक").category, "Mixed Plastics")
        self.assertEqual(parse_voice_transcript("10 kg इतर").category, "Other")

    def test_multi_item_english_batch(self):
        res = parse_voice_transcript("plastic 2kg, magnet 1kg, crt 5kg")
        self.assertEqual(res.status, "success")
        self.assertEqual(len(res.items), 3)
        self.assertEqual(
            [(i.category, i.weight_kg) for i in res.items],
            [("Mixed Plastics", 2.0), ("Motors & Magnets", 1.0), ("CRT", 5.0)],
        )
        # Top-level compatibility: first item, no clarification.
        self.assertEqual(res.category, "Mixed Plastics")
        self.assertEqual(res.weight_kg, 2.0)
        self.assertIsNone(res.clarification_prompt)
        for item in res.items:
            self.assertEqual(item.confidence, "high")
            self.assertTrue(item.raw_segment)

    def test_multi_item_marathi_english_mixed_batch(self):
        res = parse_voice_transcript("प्लास्टिक 1 किलो, PCB 2 किलो, मैगनेट 2 किलो")
        self.assertEqual(res.status, "success")
        self.assertEqual(len(res.items), 3)
        self.assertEqual(
            [(i.category, i.weight_kg) for i in res.items],
            [("Mixed Plastics", 1.0), ("PCB", 2.0), ("Motors & Magnets", 2.0)],
        )
        self.assertEqual(res.category, "Mixed Plastics")
        self.assertEqual(res.weight_kg, 1.0)
        self.assertIsNone(res.clarification_prompt)

    def test_multi_item_conjunction_and_no_separator(self):
        # Marathi conjunction "आणि"
        res = parse_voice_transcript("प्लास्टिक 1 किलो आणि PCB 2 किलो")
        self.assertEqual(len(res.items), 2)
        # Two material+weight pairs in one clause with no separator at all.
        joined = parse_voice_transcript("प्लास्टिक 1 किलो पीसीबी 2 किलो")
        self.assertEqual(len(joined.items), 2)
        self.assertEqual(joined.items[0].category, "Mixed Plastics")
        self.assertEqual(joined.items[1].category, "PCB")

    def test_single_item_regression(self):
        res = parse_voice_transcript("अडीच किलो पीसीबी")
        self.assertEqual(res.status, "success")
        self.assertEqual(res.category, "PCB")
        self.assertEqual(res.weight_kg, 2.5)
        self.assertIsNone(res.clarification_prompt)
        # A single utterance yields at most one item and keeps the old fields.
        self.assertEqual(len(res.items), 1)
        self.assertEqual(res.items[0].category, "PCB")
        self.assertEqual(res.items[0].weight_kg, 2.5)

    def test_incomplete_multi_item_keeps_single_item_behavior(self):
        # One clause has no weight -> the batch view is not trusted.
        res = parse_voice_transcript("PCB 2 किलो, प्लास्टिक")
        self.assertLessEqual(len(res.items), 1)

    def test_ambiguity_and_partial_handling(self):
        # "cable and battery" is now a clean 2-item batch, not an ambiguity.
        multi_cat = parse_voice_transcript("5 kg cable and 10 kg battery")
        self.assertEqual(multi_cat.status, "success")
        self.assertEqual(len(multi_cat.items), 2)
        self.assertEqual(multi_cat.category, "Cables")
        self.assertEqual(multi_cat.weight_kg, 5.0)
        self.assertIsNone(multi_cat.clarification_prompt)

        contradictory = parse_voice_transcript("वीस नाही तीस किलो पीसीबी")
        self.assertEqual(contradictory.status, "ambiguous")
        self.assertEqual(contradictory.category, "PCB")
        self.assertIsNone(contradictory.weight_kg)
        self.assertIsNotNone(contradictory.clarification_prompt)

        cat_only = parse_voice_transcript("पीसीबी")
        self.assertEqual(cat_only.status, "partial")
        self.assertEqual(cat_only.category, "PCB")
        self.assertIsNone(cat_only.weight_kg)

        weight_only = parse_voice_transcript("पाच किलो")
        self.assertEqual(weight_only.status, "partial")
        self.assertIsNone(weight_only.category)
        self.assertEqual(weight_only.weight_kg, 5.0)


if __name__ == "__main__":
    unittest.main()
