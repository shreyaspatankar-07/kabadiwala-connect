import 'dart:async';
import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../core/voice/voice_lot_models.dart';
import '../../core/voice/voice_lot_service.dart';

class VoiceRecordingSheet extends StatefulWidget {
  const VoiceRecordingSheet({
    super.key,
    required this.recorder,
    required this.outputPath,
    required this.locale,
    this.maxSeconds = 10,
  });

  final VoiceAudioRecorder recorder;
  final String outputPath;
  final String locale;
  final int maxSeconds;

  @override
  State<VoiceRecordingSheet> createState() => _VoiceRecordingSheetState();
}

class _VoiceRecordingSheetState extends State<VoiceRecordingSheet>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late AnimationController _pulseController;
  Timer? _countdownTimer;
  late int _remainingSeconds;
  bool _isRecordingStarted = false;
  bool _isCompleting = false;
  String? _startError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _remainingSeconds = widget.maxSeconds;
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);
    _beginRecording();
  }

  Future<void> _beginRecording() async {
    try {
      await widget.recorder.startRecording(widget.outputPath);
      if (!mounted || _isCompleting) return;
      setState(() {
        _isRecordingStarted = true;
      });
      _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (!mounted || _isCompleting) {
          timer.cancel();
          return;
        }
        if (_remainingSeconds <= 1) {
          timer.cancel();
          setState(() {
            _remainingSeconds = 0;
          });
          _handleStopAndFill();
        } else {
          setState(() {
            _remainingSeconds -= 1;
          });
        }
      });
    } catch (e) {
      await deleteTempVoiceFile(widget.outputPath);
      if (mounted) {
        setState(() {
          _startError = VoiceLocalization.unavailableBannerText(widget.locale);
        });
      }
    }
  }

  Future<void> _handleStopAndFill() async {
    if (_isCompleting) return;
    _isCompleting = true;
    _countdownTimer?.cancel();

    String? recordedPath;
    try {
      if (_isRecordingStarted) {
        recordedPath = await widget.recorder.stopRecording();
      }
    } catch (_) {
      recordedPath = null;
    }

    final finalPath = (recordedPath != null && recordedPath.isNotEmpty)
        ? recordedPath
        : widget.outputPath;

    if (!mounted) {
      await deleteTempVoiceFile(finalPath);
      return;
    }
    Navigator.of(context).pop<String?>(finalPath);
  }

  Future<void> _handleCancel() async {
    if (_isCompleting) return;
    _isCompleting = true;
    _countdownTimer?.cancel();
    await widget.recorder.cancel();
    await deleteTempVoiceFile(widget.outputPath);
    if (mounted) {
      Navigator.of(context).pop<String?>(null);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive) {
      _handleCancel();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _countdownTimer?.cancel();
    _pulseController.dispose();
    if (!_isCompleting) {
      _isCompleting = true;
      unawaited(widget.recorder.cancel());
      unawaited(deleteTempVoiceFile(widget.outputPath));
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final locale = widget.locale;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  VoiceLocalization.speakToFillLabel(locale),
                  style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                Container(
                  key: const Key('voice_countdown_badge'),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: _remainingSeconds <= 3
                        ? AppTheme.dangerRedLight
                        : AppTheme.greenGoEarnLight,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    '${_remainingSeconds}s',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w900,
                      color: _remainingSeconds <= 3
                          ? AppTheme.dangerRed
                          : AppTheme.greenGoEarn,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (_startError != null) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.dangerRedLight,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  _startError!,
                  style: const TextStyle(
                    color: AppTheme.dangerRed,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(height: 14),
            ] else ...[
              Center(
                child: ScaleTransition(
                  scale: Tween<double>(begin: 0.94, end: 1.08).animate(
                    CurvedAnimation(
                      parent: _pulseController,
                      curve: Curves.easeInOut,
                    ),
                  ),
                  child: Container(
                    width: 88,
                    height: 88,
                    decoration: BoxDecoration(
                      color: AppTheme.greenGoEarn.withValues(alpha: 0.14),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: AppTheme.greenGoEarn,
                        width: 3,
                      ),
                    ),
                    child: const Icon(
                      Icons.mic_rounded,
                      size: 46,
                      color: AppTheme.greenGoEarn,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                VoiceLocalization.samplePhrase(locale),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0F172A),
                ),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.wifi_rounded,
                      size: 18,
                      color: Color(0xFF475569),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        VoiceLocalization.privacyAndNetworkNote(locale),
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF334155),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
            ],
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 54,
                    child: OutlinedButton(
                      key: const Key('btn_voice_cancel'),
                      onPressed: _handleCancel,
                      style: OutlinedButton.styleFrom(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: Text(
                        VoiceLocalization.cancelLabel(locale),
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ),
                if (_startError == null) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: SizedBox(
                      height: 54,
                      child: ElevatedButton.icon(
                        key: const Key('btn_voice_stop_and_fill'),
                        onPressed: _isRecordingStarted ? _handleStopAndFill : null,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.greenGoEarn,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        icon: const Icon(Icons.stop_circle_rounded, size: 24),
                        label: Text(
                          VoiceLocalization.stopAndFillLabel(locale),
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
