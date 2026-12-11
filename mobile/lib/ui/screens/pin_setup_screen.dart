import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' as drift;
import 'package:flutter/material.dart';
import '../../core/audio/audio_service.dart';
import '../../core/auth/session_service.dart';
import '../../core/haptics/haptic_service.dart';
import '../../core/theme/app_theme.dart';
import '../../data/local_database.dart';
import '../widgets/big_keypad.dart';
import '../widgets/speaker_button.dart';
import 'main_navigation_shell.dart';

enum PinStep { enterInitial, confirmPin, phoneOptional }

/// PIN Setup Screen following low-literacy principles:
/// - Max 1 field per screen.
/// - Big keypad with 72dp high touch targets.
/// - Persistent speaker button on top right.
/// - Tactile haptic feedback and audio read-aloud.
class PinSetupScreen extends StatefulWidget {
  const PinSetupScreen({
    super.key,
    required this.audioService,
    required this.locale,
    this.db,
    this.onPinCompleted,
  });

  final AudioFeedbackService audioService;
  final String locale;
  final AppDatabase? db;
  final VoidCallback? onPinCompleted;

  @override
  State<PinSetupScreen> createState() => _PinSetupScreenState();
}

class _PinSetupScreenState extends State<PinSetupScreen> {
  PinStep _currentStep = PinStep.enterInitial;
  String _firstPin = '';
  String _confirmPin = '';
  String _phoneNumber = '';
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      widget.audioService
          .speakPrompt('enterPinPrompt', localeOverride: widget.locale);
    });
  }

  void _onDigitPressed(String digit) {
    setState(() {
      _errorMessage = null;
      if (_currentStep == PinStep.enterInitial) {
        if (_firstPin.length < 4) {
          _firstPin += digit;
          if (_firstPin.length == 4) {
            // Move immediately to confirmation step (no complex forms)
            _currentStep = PinStep.confirmPin;
            widget.audioService
                .speakPrompt('confirmPinPrompt', localeOverride: widget.locale);
          }
        }
      } else if (_currentStep == PinStep.confirmPin) {
        if (_confirmPin.length < 4) {
          _confirmPin += digit;
          if (_confirmPin.length == 4) {
            _validatePins();
          }
        }
      } else if (_currentStep == PinStep.phoneOptional) {
        if (_phoneNumber.length < 10) {
          _phoneNumber += digit;
        }
      }
    });
  }

  void _onBackspacePressed() {
    setState(() {
      _errorMessage = null;
      if (_currentStep == PinStep.enterInitial) {
        if (_firstPin.isNotEmpty) {
          _firstPin = _firstPin.substring(0, _firstPin.length - 1);
        }
      } else if (_currentStep == PinStep.confirmPin) {
        if (_confirmPin.isNotEmpty) {
          _confirmPin = _confirmPin.substring(0, _confirmPin.length - 1);
        } else {
          // Go back to initial entry
          _currentStep = PinStep.enterInitial;
          _firstPin = '';
          widget.audioService
              .speakPrompt('enterPinPrompt', localeOverride: widget.locale);
        }
      } else if (_currentStep == PinStep.phoneOptional) {
        if (_phoneNumber.isNotEmpty) {
          _phoneNumber = _phoneNumber.substring(0, _phoneNumber.length - 1);
        }
      }
    });
  }

  void _validatePins() {
    if (_firstPin == _confirmPin) {
      HapticService.heavyImpact();
      widget.audioService
          .speakPrompt('pinSuccess', localeOverride: widget.locale);
      _finishSetup();
    } else {
      HapticService.errorAlert();
      widget.audioService
          .speakPrompt('pinMismatch', localeOverride: widget.locale);
      setState(() {
        _errorMessage = widget.locale == 'mr'
            ? 'दोन्ही पिन जुळत नाहीत'
            : (widget.locale == 'hi'
                ? 'पिन मेल नहीं खा रहे'
                : 'PINs do not match');
        _firstPin = '';
        _confirmPin = '';
        _currentStep = PinStep.enterInitial;
      });
    }
  }

  void _finishSetup() async {
    final pinHash = sha256.convert(utf8.encode(_firstPin)).toString();

    // 0. Dynamically resolve or generate secure Zero-PII Collector ID
    final collectorId = await SessionService.getOrCreateCollectorId();

    // 1. Save fast session in SharedPreferences and KeyStore
    try {
      await SessionService.saveSession(
        collectorId: collectorId,
        pinHash: pinHash,
        locale: widget.locale,
      );
    } catch (e) {
      debugPrint('[PinSetup] Error saving session: $e');
    }

    // 2. Save heavy relational record to SQLite
    if (widget.db != null && _firstPin.isNotEmpty) {
      try {
        await widget.db!
            .into(widget.db!.collectorProfile)
            .insertOnConflictUpdate(
              CollectorProfileCompanion.insert(
                collectorId: collectorId,
                preferredLanguage: drift.Value(widget.locale),
                operatingArea: 'Palghar',
                quickPinHash: drift.Value(pinHash),
                createdAt: DateTime.now(),
              ),
            );
      } catch (e) {
        debugPrint('[PinSetup] Error saving collector profile: $e');
      }
    }

    // 3. Persist the optional phone number so Forgot-PIN OTP verification has
    //    a registered number to validate against.
    if (_phoneNumber.length == 10) {
      try {
        await SessionService.savePhone(_phoneNumber);
      } catch (e) {
        debugPrint('[PinSetup] Error saving phone: $e');
      }
    }

    widget.onPinCompleted?.call();
    if (mounted) {
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(
          builder: (_) => MainNavigationShell(
            db: widget.db,
            audioService: widget.audioService,
            initialLocale: widget.locale,
          ),
        ),
        (route) => false,
      );
    }
  }

  Widget _buildPinDots(String pin) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(4, (index) {
        final bool isFilled = index < pin.length;
        return Container(
          margin: const EdgeInsets.symmetric(horizontal: 10),
          width: 24,
          height: 24,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: isFilled ? AppTheme.greenGoEarn : Colors.transparent,
            border: Border.all(
              color: isFilled ? AppTheme.greenGoEarn : AppTheme.borderColor,
              width: 3,
            ),
          ),
        );
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isMr = widget.locale == 'mr';
    final isHi = widget.locale == 'hi';

    final String titleText;
    final String subtitleText;
    final String promptKey;

    if (_currentStep == PinStep.enterInitial) {
      promptKey = 'enterPinPrompt';
      titleText = isMr
          ? '४ अंकी पिन टाका'
          : (isHi ? '४ अंकों का पिन दर्ज करें' : 'Enter 4-Digit PIN');
      subtitleText = isMr
          ? 'अ‍ॅप सुरक्षित ठेवण्यासाठी'
          : (isHi ? 'ऐप सुरक्षित रखने के लिए' : 'To keep your account secure');
    } else if (_currentStep == PinStep.confirmPin) {
      promptKey = 'confirmPinPrompt';
      titleText = isMr
          ? 'तोच पिन पुन्हा टाका'
          : (isHi ? 'वही पिन दोबारा दर्ज करें' : 'Confirm your PIN');
      subtitleText =
          isMr ? 'खात्री करा' : (isHi ? 'पुष्टि करें' : 'Verify matching PIN');
    } else {
      promptKey = 'pinSuccess';
      titleText = isMr
          ? 'मोबाईल नंबर (ऐच्छिक)'
          : (isHi ? 'मोबाइल नंबर (वैकल्पिक)' : 'Mobile Number (Optional)');
      subtitleText = isMr
          ? 'नाही टाकला तरी चालेल'
          : (isHi ? 'छोड़ भी सकते हैं' : 'Can skip this step');
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(
          isMr ? 'पिन सेटअप' : (isHi ? 'पिन सेटअप' : 'PIN Setup'),
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: [
          SpeakerButton(
            promptKey: promptKey,
            audioService: widget.audioService,
            tooltip: isMr
                ? 'सूचना ऐका'
                : (isHi ? 'सूचना सुनें' : 'Listen Instructions'),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 12.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header title and single field
              const SizedBox(height: 12),
              Text(
                titleText,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w900,
                  color: AppTheme.textHighContrast,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                subtitleText,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.textMuted,
                ),
              ),
              const SizedBox(height: 24),

              // Single visual input area
              if (_currentStep == PinStep.enterInitial)
                _buildPinDots(_firstPin)
              else if (_currentStep == PinStep.confirmPin)
                _buildPinDots(_confirmPin)
              else
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                  decoration: BoxDecoration(
                    color: AppTheme.surfaceLight,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppTheme.borderColor, width: 2),
                  ),
                  child: Text(
                    _phoneNumber.isEmpty
                        ? (isMr
                            ? '१० अंकी मोबाईल नंबर'
                            : (isHi
                                ? '१० अंकों का मोबाइल नंबर'
                                : '10-Digit Mobile Number'))
                        : _phoneNumber,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      color: _phoneNumber.isEmpty
                          ? AppTheme.textMuted
                          : AppTheme.textHighContrast,
                      letterSpacing: 2,
                    ),
                  ),
                ),

              if (_errorMessage != null) ...[
                const SizedBox(height: 14),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  decoration: BoxDecoration(
                    color: AppTheme.dangerRedLight,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    _errorMessage!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.dangerRed,
                    ),
                  ),
                ),
              ],

              const SizedBox(height: 20),

              // For optional phone step, provide skip & continue buttons
              if (_currentStep == PinStep.phoneOptional) ...[
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _finishSetup,
                        child: Text(
                          isMr
                              ? 'सोडून द्या (Skip)'
                              : (isHi ? 'छोड़ें (Skip)' : 'Skip Step'),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.greenGoEarn,
                          foregroundColor: Colors.white,
                        ),
                        onPressed: _finishSetup,
                        child: Text(
                          isMr ? 'सुरू करा' : (isHi ? 'शुरू करें' : 'Start'),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
              ],

              // Big Keypad
              BigKeypad(
                onDigitPressed: _onDigitPressed,
                onBackspacePressed: _onBackspacePressed,
                onSubmitPressed: () {
                  if (_currentStep == PinStep.phoneOptional) {
                    _finishSetup();
                  } else if (_currentStep == PinStep.confirmPin &&
                      _confirmPin.length == 4) {
                    _validatePins();
                  }
                },
                showSubmit: _currentStep == PinStep.phoneOptional ||
                    (_currentStep == PinStep.confirmPin &&
                        _confirmPin.length == 4),
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
  }
}
