import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kabadiwala_mobile/core/audio/audio_service.dart';
import 'package:kabadiwala_mobile/core/auth/otp_service.dart';
import 'package:kabadiwala_mobile/core/auth/session_service.dart';
import 'package:kabadiwala_mobile/core/haptics/haptic_service.dart';
import 'package:kabadiwala_mobile/core/theme/app_theme.dart';
import 'package:kabadiwala_mobile/data/local_database.dart';
import 'package:kabadiwala_mobile/ui/screens/forgot_pin_otp_screen.dart';
import 'package:kabadiwala_mobile/ui/screens/pin_setup_screen.dart';

/// Fake OTP backend: accepts `123456` as the valid code.
OtpService _fakeOtpService() {
  return OtpService(
    httpClient: MockClient((request) async {
      if (request.url.path.endsWith('/auth/send-otp')) {
        return http.Response('{"detail":"OTP sent"}', 200);
      }
      if (request.url.path.endsWith('/auth/verify-otp')) {
        final valid = request.body.contains('"otp":"123456"');
        return valid
            ? http.Response('{"access_token":"test"}', 200)
            : http.Response('{"detail":"Invalid OTP"}', 401);
      }
      return http.Response('not found', 404);
    }),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late AudioFeedbackService audioService;

  setUp(() async {
    HapticService.enableHaptics = false;
    try {
      await SessionService.clearSession();
    } catch (_) {}
    db = AppDatabase.inMemory();
    audioService = AudioFeedbackService(enableAudio: false);
  });

  tearDown(() async {
    HapticService.enableHaptics = true;
    audioService.dispose();
    await db.close();
  });

  group('normalizeIndianPhone', () {
    test('accepts common Indian formats and returns E.164', () {
      expect(normalizeIndianPhone('9876543210'), '+919876543210');
      expect(normalizeIndianPhone('09876543210'), '+919876543210');
      expect(normalizeIndianPhone('919876543210'), '+919876543210');
      expect(normalizeIndianPhone('+91 98765 43210'), '+919876543210');
      expect(normalizeIndianPhone('+91-98765-43210'), '+919876543210');
    });

    test('rejects empty, short, or non-mobile numbers', () {
      expect(normalizeIndianPhone(null), isNull);
      expect(normalizeIndianPhone(''), isNull);
      expect(normalizeIndianPhone('12345'), isNull);
      expect(normalizeIndianPhone('1234567890'), isNull); // does not start 6-9
      expect(normalizeIndianPhone('+1 555 010 9999'), isNull);
    });
  });

  group('maskPhone', () {
    test('hides the middle digits, keeps last four', () {
      expect(maskPhone('+919876543210'), '+91 ***** 3210');
    });
  });

  group('TC-A01 Forgot PIN OTP gate', () {
    Widget wrap(Widget child) =>
        MaterialApp(theme: AppTheme.lightTheme, home: child);

    testWidgets('blocks reset when no phone number is registered on the device',
        (tester) async {
      await tester.pumpWidget(
        wrap(ForgotPinOtpScreen(
          db: db,
          audioService: audioService,
          locale: 'en',
          otpService: _fakeOtpService(),
        )),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('No mobile number is registered on this phone.'),
        findsOneWidget,
      );
      // No way to request an OTP without a registered number.
      expect(find.text('Send OTP'), findsNothing);
      expect(find.byType(PinSetupScreen), findsNothing);
    });

    testWidgets(
        'sends OTP to the stored number only, then unlocks PIN setup after a correct OTP',
        (tester) async {
      await SessionService.savePhone('9876543210');

      await tester.pumpWidget(
        wrap(ForgotPinOtpScreen(
          db: db,
          audioService: audioService,
          locale: 'en',
          otpService: _fakeOtpService(),
        )),
      );
      await tester.pumpAndSettle();

      // Registered number is shown masked and is not editable.
      expect(find.text('+91 ***** 3210'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);

      await tester.tap(find.widgetWithText(ElevatedButton, 'Send OTP'));
      await tester.pumpAndSettle();

      // Still gated: PIN setup not reachable until OTP verifies.
      expect(find.byType(PinSetupScreen), findsNothing);

      for (var i = 0; i < 6; i++) {
        await tester.tap(find.text('${i + 1}'));
        await tester.pump();
      }
      await tester.pumpAndSettle();

      expect(find.byType(PinSetupScreen), findsOneWidget);
    });

    testWidgets('stays on the OTP screen after a wrong OTP', (tester) async {
      await SessionService.savePhone('9876543210');

      await tester.pumpWidget(
        wrap(ForgotPinOtpScreen(
          db: db,
          audioService: audioService,
          locale: 'en',
          otpService: _fakeOtpService(),
        )),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Send OTP'));
      await tester.pumpAndSettle();

      for (var i = 0; i < 6; i++) {
        await tester.tap(find.text('9'));
        await tester.pump();
      }
      await tester.pumpAndSettle();

      expect(find.text('Incorrect OTP. Please try again.'), findsOneWidget);
      expect(find.byType(PinSetupScreen), findsNothing);
    });
  });
}
