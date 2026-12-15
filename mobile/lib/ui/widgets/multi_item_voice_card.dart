import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../core/voice/voice_lot_models.dart';

/// Batch (multi-item) voice intake card.
///
/// Rendered instead of [VoiceConfirmationCard] when a voice response carries a
/// valid multi-item batch, so the collector sees every parsed item with its
/// payout before saving N separate lots in one tap.
class MultiItemVoiceCard extends StatelessWidget {
  const MultiItemVoiceCard({
    super.key,
    required this.locale,
    required this.items,
    required this.ratePerKg,
    required this.onRemoveItem,
    required this.onSaveAll,
    required this.onReRecord,
    this.onCombineSingleLot,
    this.transcript,
    this.isSaving = false,
  });

  final String locale;

  /// Canonical category id -> weight in kg for each parsed batch item.
  final List<ParsedVoiceLotItem> items;

  /// Live rate-card lookup: returns the per-kg payout for a category.
  final double Function(String category) ratePerKg;

  final ValueChanged<int> onRemoveItem;
  final VoidCallback onSaveAll;
  final VoidCallback onReRecord;

  /// Merges every batch item into ONE consolidated lot instead of N lots.
  final VoidCallback? onCombineSingleLot;
  final String? transcript;
  final bool isSaving;

  double get _combinedWeightKg =>
      items.fold(0.0, (acc, item) => acc + item.weightKg);

  double get _combinedPayoutInr => items.fold(
        0.0,
        (acc, item) => acc + (item.weightKg * ratePerKg(item.category)),
      );

  String get _combinedWeightLabel =>
      '${_combinedWeightKg.toStringAsFixed(_combinedWeightKg.truncateToDouble() == _combinedWeightKg ? 0 : 2)} kg';

  @override
  Widget build(BuildContext context) {
    final isHi = locale == 'hi';
    final isEn = locale == 'en';
    final count = items.length;

    final headerTitle = isHi
        ? 'बैच आवाज़ एंट्री ($count आइटम)'
        : (isEn
            ? 'Batch Voice Intake ($count Items)'
            : 'बॅच आवाज एंट्री ($count वस्तू)');
    final heardLabel = isHi ? 'सुना गया: ' : (isEn ? 'Heard: ' : 'ऐकलेले: ');
    final combinedWeightLabel =
        isHi ? 'कुल वजन' : (isEn ? 'Combined Weight' : 'एकूण वजन');
    final combinedPayoutLabel = isHi
        ? 'कुल अनुमानित राशि'
        : (isEn ? 'Combined Estimated Payout' : 'एकूण अंदाजे रक्कम');
    final saveLabel = isHi
        ? 'सभी सहेजें ($count लॉट)'
        : (isEn ? 'Save All ($count Lots)' : 'सर्व जतन करा ($count लॉट)');
    final reRecordLabel =
        isHi ? 'फिर बोलें' : (isEn ? 'Re-record' : 'पुन्हा बोला');
    final combineLabel = isHi
        ? 'एक लॉट में मिलाएं ($_combinedWeightLabel)'
        : (isEn
            ? 'Combine as 1 Lot ($_combinedWeightLabel)'
            : 'एका लॉटमध्ये एकत्र करा ($_combinedWeightLabel)');

    return Container(
      key: const Key('multi_item_voice_card'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFF0284C7), width: 2.5),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.playlist_add_check_rounded,
                color: Color(0xFF0284C7),
                size: 24,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  headerTitle,
                  key: const Key('multi_item_voice_header'),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
          if (transcript != null && transcript!.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Text(
                '$heardLabel"$transcript"',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF334155),
                ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          for (var i = 0; i < items.length; i++) ...[
            _MultiItemRow(
              index: i,
              locale: locale,
              item: items[i],
              payoutInr: items[i].weightKg * ratePerKg(items[i].category),
              onRemove: isSaving ? null : () => onRemoveItem(i),
            ),
            if (i != items.length - 1) const SizedBox(height: 8),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _SummaryTile(
                  icon: Icons.scale_rounded,
                  label: combinedWeightLabel,
                  value: _combinedWeightLabel,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _SummaryTile(
                  icon: Icons.currency_rupee_rounded,
                  label: combinedPayoutLabel,
                  value: '₹${_combinedPayoutInr.round()}',
                  highlight: true,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              SizedBox(
                height: 52,
                child: ElevatedButton.icon(
                  key: const Key('btn_multi_item_save_all'),
                  onPressed: isSaving ? null : onSaveAll,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.greenGoEarn,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: isSaving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.save_alt_rounded, size: 20),
                  label: Text(
                    saveLabel,
                    style: const TextStyle(fontWeight: FontWeight.w900),
                  ),
                ),
              ),
              if (onCombineSingleLot != null)
                SizedBox(
                  height: 52,
                  child: OutlinedButton.icon(
                    key: const Key('btn_multi_item_combine_single'),
                    onPressed: isSaving ? null : onCombineSingleLot,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppTheme.greenGoEarn,
                      side: const BorderSide(
                        color: AppTheme.greenGoEarn,
                        width: 2,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.merge_rounded, size: 20),
                    label: Text(
                      combineLabel,
                      style: const TextStyle(fontWeight: FontWeight.w900),
                    ),
                  ),
                ),
              SizedBox(
                height: 52,
                child: OutlinedButton.icon(
                  key: const Key('btn_multi_item_re_record'),
                  onPressed: isSaving ? null : onReRecord,
                  style: OutlinedButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: const Icon(Icons.mic_rounded, size: 20),
                  label: Text(
                    reRecordLabel,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MultiItemRow extends StatelessWidget {
  const _MultiItemRow({
    required this.index,
    required this.locale,
    required this.item,
    required this.payoutInr,
    this.onRemove,
  });

  final int index;
  final String locale;
  final ParsedVoiceLotItem item;
  final double payoutInr;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final weightStr = item.weightKg.truncateToDouble() == item.weightKg
        ? item.weightKg.toStringAsFixed(0)
        : item.weightKg.toStringAsFixed(2);

    return Container(
      key: Key('multi_item_row_$index'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  VoiceLocalization.localizedCategoryName(
                      item.category, locale),
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w900,
                    color: Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '$weightStr kg  •  ₹${payoutInr.round()}',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF64748B),
                  ),
                ),
              ],
            ),
          ),
          if (onRemove != null)
            SizedBox(
              width: 40,
              height: 40,
              child: IconButton(
                key: Key('btn_multi_item_remove_$index'),
                onPressed: onRemove,
                tooltip: 'Remove',
                icon: const Icon(Icons.close_rounded, size: 20),
                color: const Color(0xFF94A3B8),
                padding: EdgeInsets.zero,
              ),
            ),
        ],
      ),
    );
  }
}

class _SummaryTile extends StatelessWidget {
  const _SummaryTile({
    required this.icon,
    required this.label,
    required this.value,
    this.highlight = false,
  });

  final IconData icon;
  final String label;
  final String value;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: highlight ? AppTheme.greenGoEarnLight : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: highlight
              ? AppTheme.greenGoEarn.withValues(alpha: 0.4)
              : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                icon,
                size: 14,
                color:
                    highlight ? AppTheme.greenGoEarn : const Color(0xFF64748B),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF64748B),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            value,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w900,
              color: highlight ? AppTheme.greenGoEarn : const Color(0xFF0F172A),
            ),
          ),
        ],
      ),
    );
  }
}
