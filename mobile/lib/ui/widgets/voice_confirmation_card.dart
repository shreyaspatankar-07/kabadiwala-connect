import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../core/voice/voice_lot_models.dart';

class VoiceConfirmationCard extends StatelessWidget {
  const VoiceConfirmationCard({
    super.key,
    required this.locale,
    required this.transcript,
    required this.displayCategory,
    required this.displayWeightKg,
    required this.estimatedPayoutInr,
    required this.isConfirmed,
    required this.onConfirm,
    required this.onSpeakAgain,
    required this.onReplayAudio,
    this.clarificationPrompt,
    this.edgeAiConflictCategory,
    this.voiceConflictCategory,
    this.onSelectConflictCategory,
  });

  final String locale;
  final String transcript;
  final String? displayCategory;
  final double? displayWeightKg;
  final double estimatedPayoutInr;
  final bool isConfirmed;
  final VoidCallback onConfirm;
  final VoidCallback onSpeakAgain;
  final VoidCallback onReplayAudio;
  final String? clarificationPrompt;
  final String? edgeAiConflictCategory;
  final String? voiceConflictCategory;
  final ValueChanged<String>? onSelectConflictCategory;

  @override
  Widget build(BuildContext context) {
    final isHi = locale == 'hi';
    final isEn = locale == 'en';

    final title = isHi
        ? 'जानकारी जांचें'
        : (isEn ? 'Verify Details' : 'माहिती तपासा');
    final heardLabel = isHi
        ? 'सुना गया: '
        : (isEn ? 'Heard: ' : 'ऐकलेले: ');
    final badgeText = isConfirmed
        ? (isHi ? 'पुष्ट किया गया ✓' : (isEn ? 'Confirmed ✓' : 'पक्के झाले ✓'))
        : (isHi
            ? 'पुष्टि बाकी'
            : (isEn ? 'Needs Check' : 'तपासणी बाकी'));

    final hasConflict = edgeAiConflictCategory != null &&
        voiceConflictCategory != null &&
        edgeAiConflictCategory != voiceConflictCategory;

    return Container(
      key: const Key('voice_confirmation_card'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isConfirmed ? AppTheme.greenGoEarn : const Color(0xFF0284C7),
          width: 2.5,
        ),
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
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.record_voice_over_rounded,
                    color: isConfirmed
                        ? AppTheme.greenGoEarn
                        : const Color(0xFF0284C7),
                    size: 24,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ],
              ),
              Container(
                key: const Key('voice_confirmation_status_badge'),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: isConfirmed
                      ? AppTheme.greenGoEarnLight
                      : const Color(0xFFFEF3C7),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  badgeText,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w900,
                    color: isConfirmed
                        ? AppTheme.greenGoEarn
                        : const Color(0xFFB45309),
                  ),
                ),
              ),
            ],
          ),
          if (transcript.isNotEmpty) ...[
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
          Row(
            children: [
              Expanded(
                child: _MetricTile(
                  icon: Icons.category_rounded,
                  label: isHi ? 'प्रकार' : (isEn ? 'Category' : 'प्रकार'),
                  value: displayCategory != null
                      ? VoiceLocalization.localizedCategoryName(
                          displayCategory!,
                          locale,
                        )
                      : '—',
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _MetricTile(
                  icon: Icons.scale_rounded,
                  label: isHi ? 'वजन' : (isEn ? 'Weight' : 'वजन'),
                  value: displayWeightKg != null
                      ? '${displayWeightKg!.truncateToDouble() == displayWeightKg ? displayWeightKg!.toStringAsFixed(0) : displayWeightKg!.toStringAsFixed(2)} kg'
                      : '—',
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _MetricTile(
                  icon: Icons.currency_rupee_rounded,
                  label: isHi ? 'अनुमानित' : (isEn ? 'Payout' : 'अंदाजे'),
                  value: '₹${estimatedPayoutInr.round()}',
                  highlight: true,
                ),
              ),
            ],
          ),
          if (hasConflict && onSelectConflictCategory != null) ...[
            const SizedBox(height: 12),
            Container(
              key: const Key('voice_edge_conflict_box'),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFF59E0B), width: 1.5),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    isHi
                        ? 'फोटो और आवाज़ में अंतर है — सही प्रकार चुनें:'
                        : (isEn
                            ? 'Photo & voice suggest different categories — tap to choose:'
                            : 'फोटो आणि आवाजात फरक आहे — योग्य प्रकार निवडा:'),
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF92400E),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          key: Key('btn_conflict_edge_$edgeAiConflictCategory'),
                          onPressed: () =>
                              onSelectConflictCategory!(edgeAiConflictCategory!),
                          icon: const Icon(Icons.photo_camera_rounded, size: 18),
                          label: Text(
                            VoiceLocalization.localizedCategoryName(
                              edgeAiConflictCategory!,
                              locale,
                            ),
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ElevatedButton.icon(
                          key: Key('btn_conflict_voice_$voiceConflictCategory'),
                          onPressed: () =>
                              onSelectConflictCategory!(voiceConflictCategory!),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF0284C7),
                            foregroundColor: Colors.white,
                          ),
                          icon: const Icon(Icons.mic_rounded, size: 18),
                          label: Text(
                            VoiceLocalization.localizedCategoryName(
                              voiceConflictCategory!,
                              locale,
                            ),
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
          if (clarificationPrompt != null && clarificationPrompt!.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF3C7),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                clarificationPrompt!,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF92400E),
                ),
              ),
            ),
          ],
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              SizedBox(
                height: 48,
                child: ElevatedButton.icon(
                  key: const Key('btn_voice_confirm_correct'),
                  onPressed: onConfirm,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.greenGoEarn,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: const Icon(Icons.check_circle_rounded, size: 20),
                  label: Text(
                    isHi ? 'सही है' : (isEn ? 'Correct' : 'बरोबर आहे'),
                    style: const TextStyle(fontWeight: FontWeight.w900),
                  ),
                ),
              ),
              SizedBox(
                height: 48,
                child: OutlinedButton.icon(
                  key: const Key('btn_voice_speak_again'),
                  onPressed: onSpeakAgain,
                  style: OutlinedButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: const Icon(Icons.mic_rounded, size: 20),
                  label: Text(
                    isHi ? 'फिर बोलें' : (isEn ? 'Speak Again' : 'पुन्हा बोला'),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ),
              SizedBox(
                height: 48,
                child: OutlinedButton.icon(
                  key: const Key('btn_voice_replay_audio'),
                  onPressed: onReplayAudio,
                  style: OutlinedButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: const Icon(Icons.volume_up_rounded, size: 20),
                  label: Text(
                    isHi ? 'सुनें' : (isEn ? 'Replay' : 'ऐका'),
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

class _MetricTile extends StatelessWidget {
  const _MetricTile({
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
                color: highlight ? AppTheme.greenGoEarn : const Color(0xFF64748B),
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
