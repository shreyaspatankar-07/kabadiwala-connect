import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/audio/audio_service.dart';
import '../../core/auth/auth_token_service.dart';
import '../../core/auth/otp_service.dart';
import '../../core/auth/session_service.dart';
import '../../core/haptics/haptic_service.dart';
import '../../core/theme/app_theme.dart';
import '../../data/local_database.dart';
import '../widgets/big_keypad.dart';
import '../widgets/speaker_button.dart';
import 'pin_setup_screen.dart';

/// Normalises an Indian mobile number to E.164 (`+91XXXXXXXXXX`).
///
/// Accepts `9876543210`, `09876543210`, `919876543210`, `+91 98765 43210`
/// and any of those with spaces/dashes. Returns `null` when the input does
/// not contain a valid 10-digit Indian mobile number.
String? normalizeIndianPhone(String? raw) {
  if (raw == null) return null;
  final digits = raw.replaceAll(RegExp(r'\D'), '');
  final String national;
  if (digits.length == 10) {
    national = digits;
  } else if (digits.length == 11 && digits.startsWith('0')) {
    national = digits.substring(1);
  } else if (digits.length == 12 && digits.startsWith('91')) {
    national = digits.substring(2);
  } else {
    return null;
  }
  // Indian mobile numbers start with 6-9.
  if (!RegExp(r'^[6-9]\d{9}$').hasMatch(national)) return null;
  return '+91$national';
}

/// Masks an E.164 number for display: `+919876543210` -> `+91 ***** 43210`.
String maskPhone(String phoneE164) {
  if (phoneE164.length < 5) return phoneE164;
  final last4 = phoneE164.substring(phoneE164.length - 4);
  return '+91 ***** $last4';
}

/// Forgot PIN / Reset PIN identity gate.
///
/// The collector must prove ownership of the phone number registered on this
/// device ([SessionService.getPhone]) via [OtpService] before a new PIN can be
/// entered. The phone number is never editable here, so an unauthenticated
/// user cannot request an OTP for somebody else's number.
class ForgotPinOtpScreen extends StatefulWidget {
  const ForgotPinOtpScreen({
    super.key,
    required this.db,
    required this.audioService,
    required this.locale,
    this.otpService,
  });

  final AppDatabase db;
  final AudioFeedbackService audioService;
  final String locale;

  /// Injectable for tests; defaults to the production [OtpService].
  final OtpService? otpService;

  @override
  State<ForgotPinOtpScreen> createState() => _ForgotPinOtpScreenState();
}

class _ForgotPinOtpScreenState extends State<ForgotPinOtpScreen> {
  late final OtpService _otpService = widget.otpService ?? OtpService();

  String? _registeredPhone;
  String _enteredOtp = '';
  String? _errorMessage;
  bool _isLoadingPhone = true;
  bool _isSending = false;
  bool _isVerifying = false;
  bool _otpSent = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadRegisteredPhone());
  }

  bool get _isMr => widget.locale == 'mr';
  bool get _isHi => widget.locale == 'hi';

  String _t(String mr, String hi, String en) => _isMr ? mr : (_isHi ? hi : en);

  Future<void> _loadRegisteredPhone() async {
    final stored = await SessionService.getPhone();
    final normalized = normalizeIndianPhone(stored);
    if (!mounted) return;
    setState(() {
      _registeredPhone = normalized;
      _isLoadingPhone = false;
    });
    if (normalized == null) {
      unawaited(widget.audioService.speakCustomText(
        _t(
          'मोबाईल नंबर नोंदणीकृत नाही. कृपया प्रोफाइलमध्ये नंबर जोडा.',
          'मोबाइल नंबर पंजीकृत नहीं है। कृपया प्रोफ़ाइल में नंबर जोड़ें।',
          'No registered mobile number. Please add your number in Profile.',
        ),
        localeOverride: widget.locale,
      ));
    }
  }

  Future<void> _sendOtp() async {
    final phone = _registeredPhone;
    if (phone == null || _isSending) return;
    await HapticService.mediumImpact();
    setState(() {
      _isSending = true;
      _errorMessage = null;
    });
    try {
      await _otpService.sendOtp(phone);
      if (!mounted) return;
      setState(() {
        _isSending = false;
        _otpSent = true;
      });
      unawaited(widget.audioService.speakCustomText(
        _t('ओटीपी पाठवला आहे.', 'ओटीपी भेजा गया है।', 'OTP sent.'),
        localeOverride: widget.locale,
      ));
    } on OtpServiceException {
      await HapticService.errorAlert();
      if (!mounted) return;
      setState(() {
        _isSending = false;
        _errorMessage = _t(
          'ओटीपी पाठवता आला नाही. इंटरनेट तपासा.',
          'ओटीपी नहीं भेजा जा सका। इंटरनेट जांचें।',
          'Could not send OTP. Check your internet connection.',
        );
      });
    }
  }

  void _onDigitPressed(String digit) {
    if (_isVerifying || !_otpSent) return;
    HapticService.lightImpact();
    setState(() {
      _errorMessage = null;
      if (_enteredOtp.length < 6) {
        _enteredOtp += digit;
        if (_enteredOtp.length == 6) {
          unawaited(_verifyOtp(_enteredOtp));
        }
      }
    });
  }

  void _onBackspacePressed() {
    if (_isVerifying || !_otpSent) return;
    HapticService.lightImpact();
    setState(() {
      _errorMessage = null;
      if (_enteredOtp.isNotEmpty) {
        _enteredOtp = _enteredOtp.substring(0, _enteredOtp.length - 1);
      }
    });
  }

  Future<void> _verifyOtp(String otp) async {
    final phone = _registeredPhone;
    if (phone == null) return;
    setState(() => _isVerifying = true);

    bool isValid = false;
    bool hadError = false;
    try {
      isValid = await _otpService.verifyOtp(phone, otp);
    } on OtpServiceException {
      hadError = true;
    }
    if (!mounted) return;

    if (isValid) {
      await HapticService.heavyImpact();

      // OTP ownership is proven: capture the backend JWT so authenticated calls
      // such as /voice/parse-lot work for the rest of the session.
      try {
        await AuthTokenService.instance
            .provisionWithOtp(phone: phone, otp: otp);
      } catch (_) {}
      setState(() => _isVerifying = false);
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => PinSetupScreen(
            db: widget.db,
            audioService: widget.audioService,
            locale: widget.locale,
          ),
        ),
      );
      return;
    }

    await HapticService.errorAlert();
    if (!mounted) return;
    setState(() {
      _isVerifying = false;
      _enteredOtp = '';
      _errorMessage = hadError
          ? _t(
              'इंटरनेट तपासा आणि पुन्हा प्रयत्न करा.',
              'इंटरनेट जांचें और फिर कोशिश करें।',
              'Check your internet connection and try again.',
            )
          : _t(
              'चुकीचा ओटीपी! पुन्हा प्रयत्न करा.',
              'गलत ओटीपी! फिर कोशिश करें।',
              'Incorrect OTP. Please try again.',
            );
    });
  }

  @override
  Widget build(BuildContext context) {
    final resetTitle = _t('नवीन पिन बनवा', 'नया पिन बनाएं', 'Reset PIN');
    final verifyTitle = _t('ओटीपी टाका', 'ओटीपी दर्ज करें', 'Enter OTP');

    return Scaffold(
      appBar: AppBar(
        title: Text(
          resetTitle,
          style: const TextStyle(fontWeight: FontWeight.w900),
        ),
        actions: [
          SpeakerButton(
            promptKey: 'enterPinPrompt',
            audioService: widget.audioService,
            tooltip: _t('सूचना ऐका', 'सूचना सुनें', 'Listen Instructions'),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: SafeArea(
        child: _isLoadingPhone
            ? const Center(child: CircularProgressIndicator())
            : SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                    horizontal: 24.0, vertical: 16.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Icon(
                      Icons.lock_reset_rounded,
                      size: 56,
                      color: AppTheme.greenGoEarn,
                    ),
                    const SizedBox(height: 12),
                    if (_registeredPhone == null)
                      ..._buildNoPhoneState()
                    else
                      ..._buildOtpState(verifyTitle),
                  ],
                ),
              ),
      ),
    );
  }

  List<Widget> _buildNoPhoneState() {
    return [
      Text(
        _t(
          'या फोनवर मोबाईल नंबर नोंदणीकृत नाही.',
          'इस फोन पर मोबाइल नंबर पंजीकृत नहीं है।',
          'No mobile number is registered on this phone.',
        ),
        textAlign: TextAlign.center,
        style: const TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w800,
          color: AppTheme.textHighContrast,
        ),
      ),
      const SizedBox(height: 8),
      Text(
        _t(
          'आधी प्रोफाइलमध्ये तुमचा मोबाईल नंबर जोडा, नंतर पिन बदला.',
          'पहले प्रोफ़ाइल में अपना मोबाइल नंबर जोड़ें, फिर पिन बदलें।',
          'Add your mobile number in Profile first, then reset your PIN.',
        ),
        textAlign: TextAlign.center,
        style: const TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: AppTheme.textMuted,
        ),
      ),
    ];
  }

  List<Widget> _buildOtpState(String verifyTitle) {
    return [
      Text(
        _otpSent ? verifyTitle : _t('ओटीपी पाठवा', 'ओटीपी भेजें', 'Send OTP'),
        textAlign: TextAlign.center,
        style: const TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w900,
          color: AppTheme.textHighContrast,
        ),
      ),
      const SizedBox(height: 8),
      Text(
        maskPhone(_registeredPhone!),
        textAlign: TextAlign.center,
        style: const TextStyle(
          fontSize: 22,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.5,
          color: AppTheme.greenGoEarn,
        ),
      ),
      const SizedBox(height: 16),
      if (!_otpSent)
        ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: AppTheme.greenGoEarn,
            foregroundColor: Colors.white,
            minimumSize: const Size.fromHeight(56),
          ),
          onPressed: _isSending ? null : _sendOtp,
          icon: const Icon(Icons.sms_rounded),
          label: _isSending
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                      strokeWidth: 2.5, color: Colors.white),
                )
              : Text(
                  _t('ओटीपी पाठवा', 'ओटीपी भेजें', 'Send OTP'),
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w800),
                ),
        )
      else ...[
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: List.generate(6, (index) {
            final isFilled = index < _enteredOtp.length;
            return Container(
              margin: const EdgeInsets.symmetric(horizontal: 6),
              width: 18,
              height: 18,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isFilled ? AppTheme.greenGoEarn : Colors.transparent,
                border: Border.all(
                  color: _errorMessage != null
                      ? AppTheme.dangerRed
                      : (isFilled
                          ? AppTheme.greenGoEarn
                          : Colors.grey.shade400),
                  width: 2.5,
                ),
              ),
            );
          }),
        ),
        const SizedBox(height: 12),
        TextButton.icon(
          onPressed: _isSending ? null : _sendOtp,
          icon: const Icon(Icons.refresh_rounded, size: 18),
          label: Text(
            _t('ओटीपी पुन्हा पाठवा', 'ओटीपी फिर भेजें', 'Resend OTP'),
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
        if (_isVerifying)
          const Padding(
            padding: EdgeInsets.only(top: 4),
            child: Center(
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2.5),
              ),
            ),
          ),
      ],
      if (_errorMessage != null) ...[
        const SizedBox(height: 12),
        Text(
          _errorMessage!,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: AppTheme.dangerRed,
            fontWeight: FontWeight.w700,
            fontSize: 14,
          ),
        ),
      ],
      if (_otpSent) ...[
        const SizedBox(height: 12),
        BigKeypad(
          onDigitPressed: _onDigitPressed,
          onBackspacePressed: _onBackspacePressed,
          onSubmitPressed: () {},
          showSubmit: false,
          showDecimal: false,
        ),
      ],
    ];
  }
}
