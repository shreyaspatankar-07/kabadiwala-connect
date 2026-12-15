import '../../data/local_database.dart';

/// Immutable snapshot of the "In Possession" pickups a collector has chosen to
/// bundle into a single recycler lot.
///
/// Aggregation lives in [BundledPickupSelection.fromPickups] so the weighting
/// and category-uniformity rules stay unit-testable without any UI.
class BundledPickupSelection {
  const BundledPickupSelection({
    required this.pickupIds,
    required this.pickupCodes,
    required this.totalWeightKg,
    this.uniformCategory,
  });

  /// Drift primary keys of the selected `CollectedPickups` rows.
  final List<String> pickupIds;

  /// Human readable public codes (e.g. `KC-P-0007`) in selection order.
  final List<String> pickupCodes;

  /// Combined weight of every selected pickup, in kilograms.
  final double totalWeightKg;

  /// Non-null only when every selected pickup shares the exact same normalized
  /// e-waste category. Holds the original (non-normalized) label so it can be
  /// handed straight to `AddLotScreen.initialCategory`.
  final String? uniformCategory;

  int get count => pickupIds.length;
  bool get isEmpty => pickupIds.isEmpty;
  bool get isNotEmpty => pickupIds.isNotEmpty;

  /// Comma separated pickup codes for compact badge display.
  String get codesLabel => pickupCodes.join(', ');

  /// Collapses `Mixed Plastics`, `Mixed_Plastics` and `mixed plastics` to the
  /// same key so casing/underscore differences never look like a mismatch.
  static String normalizeCategory(String? raw) =>
      (raw ?? '').toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

  /// Resolves the best available weight for a pickup: the explicit captured
  /// weight when present, otherwise the midpoint of the citizen's declared
  /// weight bracket (e.g. `5-20 kg` -> 12.5, `50+` -> 50).
  static double? resolveWeightKg(CollectedPickup pickup) {
    final explicit = pickup.collectedWeightKg;
    if (explicit != null && explicit > 0) return explicit;

    final hint = pickup.weightCategory;
    if (hint == null || hint.trim().isEmpty) return null;
    final cleaned = hint.toLowerCase();

    final range = RegExp(r'(\d+(?:\.\d+)?)\s*[-–]\s*(\d+(?:\.\d+)?)')
        .firstMatch(cleaned);
    if (range != null) {
      final low = double.tryParse(range.group(1)!);
      final high = double.tryParse(range.group(2)!);
      if (low != null && high != null && high >= low) return (low + high) / 2;
    }

    final single = RegExp(r'(\d+(?:\.\d+)?)').firstMatch(cleaned);
    if (single != null) {
      final value = double.tryParse(single.group(1)!);
      if (value != null && value > 0) return value;
    }
    return null;
  }

  /// Builds a selection from the pickups the collector ticked.
  ///
  /// [uniformCategory] is set only when every pickup normalizes to the same
  /// category; otherwise it stays `null` so the caller leaves the category
  /// untouched and lets the collector choose.
  static BundledPickupSelection fromPickups(
    Iterable<CollectedPickup> pickups,
  ) {
    final list = pickups.toList(growable: false);
    final ids = <String>[];
    final codes = <String>[];
    var totalWeightKg = 0.0;
    String? firstNormalized;
    String? firstLabel;
    var isMixed = false;

    for (final pickup in list) {
      ids.add(pickup.id);
      codes.add(pickup.publicCode);
      totalWeightKg += resolveWeightKg(pickup) ?? 0;

      final normalized = normalizeCategory(pickup.primaryCategory);
      if (firstNormalized == null) {
        firstNormalized = normalized;
        firstLabel = pickup.primaryCategory;
      } else if (normalized != firstNormalized) {
        isMixed = true;
      }
    }

    final hasUniformCategory = list.isNotEmpty &&
        !isMixed &&
        (firstNormalized?.isNotEmpty ?? false);

    return BundledPickupSelection(
      pickupIds: List<String>.unmodifiable(ids),
      pickupCodes: List<String>.unmodifiable(codes),
      totalWeightKg: totalWeightKg,
      uniformCategory: hasUniformCategory ? firstLabel : null,
    );
  }
}
