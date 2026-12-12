import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:kabadiwala_mobile/core/audio/audio_service.dart';
import 'package:kabadiwala_mobile/core/auth/session_service.dart';
import 'package:kabadiwala_mobile/core/handover/offline_handover_service.dart';
import 'package:kabadiwala_mobile/core/hardware/image_processor.dart';
import 'package:kabadiwala_mobile/core/haptics/haptic_service.dart';
import 'package:kabadiwala_mobile/core/theme/app_theme.dart';
import 'package:kabadiwala_mobile/data/local_database.dart';
import 'package:kabadiwala_mobile/data/models/pickup_request_model.dart';
import 'package:kabadiwala_mobile/data/repositories/price_repository.dart';
import 'package:kabadiwala_mobile/ui/screens/main_navigation_shell.dart';
import 'package:kabadiwala_mobile/ui/screens/pin_login_screen.dart';
import 'package:kabadiwala_mobile/ui/screens/price_board_screen.dart';
import 'package:kabadiwala_mobile/ui/screens/profile_screen.dart';
import 'package:kabadiwala_mobile/ui/widgets/pickup_alert_dialog.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late AudioFeedbackService audioService;

  setUp(() async {
    HapticService.enableHaptics = false;
    await SessionService.clearSession();
    db = AppDatabase.inMemory();
    audioService = AudioFeedbackService(enableAudio: false);
  });

  tearDown(() async {
    HapticService.enableHaptics = true;
    audioService.dispose();
    await db.close();
  });

  group('Phase 3 Mobile Audit & Bug Fixes', () {
    testWidgets('TC-A01: PinLoginScreen never bypasses PIN when quickPinHash is null',
        (tester) async {
      final profile = CollectorProfileData(
        collectorId: 'KC-C-TEST-01',
        preferredLanguage: 'en',
        operatingArea: 'Nagpur',
        quickPinHash: null,
        createdAt: DateTime.now(),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: PinLoginScreen(
            db: db,
            audioService: audioService,
            profile: profile,
            initialLocale: 'en',
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Enter arbitrary 4 digits "1234"
      for (final d in ['1', '2', '3', '4']) {
        await tester.tap(find.text(d).first);
        await tester.pump();
      }
      await tester.pumpAndSettle();

      // Must NOT navigate into MainNavigationShell
      expect(find.byType(MainNavigationShell), findsNothing);
      expect(find.textContaining('No PIN configured'), findsOneWidget);
    });

    testWidgets('TC-A01 & TC-A03: ProfileScreen Change PIN requires current PIN verification',
        (tester) async {
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const currentPin = '1357';
      final currentHash = sha256.convert(utf8.encode(currentPin)).toString();
      await SessionService.saveSession(
        collectorId: 'KC-C-PROF-01',
        pinHash: currentHash,
        locale: 'en',
      );
      await db.into(db.collectorProfile).insert(
            CollectorProfileCompanion.insert(
              collectorId: 'KC-C-PROF-01',
              preferredLanguage: const Value('en'),
              operatingArea: 'Pune',
              quickPinHash: Value(currentHash),
              createdAt: DateTime.now(),
            ),
          );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: ProfileScreen(
            db: db,
            audioService: audioService,
            locale: 'en',
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Wrong current PIN must fail
      await tester.enterText(find.byKey(const Key('input_current_pin')), '9999');
      await tester.enterText(find.byKey(const Key('input_new_pin')), '2468');
      await tester.enterText(find.byKey(const Key('input_confirm_pin')), '2468');
      await tester.ensureVisible(find.byKey(const Key('btn_change_pin')));
      await tester.tap(find.byKey(const Key('btn_change_pin')));
      await tester.pumpAndSettle();

      expect(find.text('Current PIN is incorrect.'), findsOneWidget);

      // Correct current PIN succeeds and persists new hash
      await tester.enterText(find.byKey(const Key('input_current_pin')), currentPin);
      await tester.ensureVisible(find.byKey(const Key('btn_change_pin')));
      await tester.tap(find.byKey(const Key('btn_change_pin')));
      await tester.pumpAndSettle();

      expect(find.text('PIN updated successfully!'), findsOneWidget);
      final newHash = sha256.convert(utf8.encode('2468')).toString();
      expect(await SessionService.verifyPin(newHash), isTrue);
    });

    testWidgets('TC-A02: Dynamic language switching updates MainNavigationShell immediately',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: MainNavigationShell(
            db: db,
            audioService: audioService,
            initialLocale: 'mr',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('दर फलक'), findsOneWidget);

      // Switch to English via AppBar language switcher
      await tester.tap(find.byKey(const Key('shell_language_switcher')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('English'));
      await tester.pumpAndSettle();

      expect(find.text('Price Board'), findsOneWidget);
      expect(await SessionService.getPreferredLocale(), 'en');
    });

    testWidgets('TC-A04: PriceBoardScreen renders proper English text & no overflow on narrow width',
        (tester) async {
      tester.view.physicalSize = const Size(320, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final priceRepo = PriceRepository(db);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: PriceBoardScreen(
            audioService: audioService,
            priceRepository: priceRepo,
            district: 'Chhatrapati Sambhajinagar',
            locale: 'en',
            enableLiveStream: false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Govt. Benchmark Price Board'), findsOneWidget);
      expect(find.textContaining('District: Chhatrapati Sambhajinagar'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    test('TC-A06: ImageProcessor produces valid decodable JPEG <= 200 KB for oversized images',
        () async {
      // Create a noisy 1600x1600 image that exceeds 200 KB as uncompressed/high-quality JPEG
      final largeImg = img.Image(width: 1400, height: 1400);
      for (int y = 0; y < largeImg.height; y++) {
        for (int x = 0; x < largeImg.width; x++) {
          largeImg.setPixelRgb(x, y, (x * 7 + y) % 256, (y * 11) % 256, (x * y) % 256);
        }
      }
      final rawJpg = Uint8List.fromList(img.encodeJpg(largeImg, quality: 98));
      expect(rawJpg.length, greaterThan(ImageProcessor.maxPhotoSizeBytes));

      final processed = await ImageProcessor.processImage(
        rawBytes: rawJpg,
        photoId: 'IMG_COMPRESS_TEST',
      );

      expect(processed.sizeBytes, lessThanOrEqualTo(ImageProcessor.maxPhotoSizeBytes));
      final decodedBack = img.decodeImage(processed.bytes);
      expect(decodedBack, isNotNull);
    });

    test('Canonical HMAC signing matches backend 6-key subset deterministically', () {
      final fullPayload = {
        'lot_id': 'KC-MH-2612-ABC12',
        'handover_ref_no': 'W7DC8J',
        'weight_kg': 12.345,
        'gps_lat': 19.0760123,
        'gps_lng': 72.8777123,
        'timestamp': '2026-12-10T10:00:00.000Z',
        'category': 'PCB',
        'quoted_price': 4200.0,
      };
      final minimalCanonical = {
        'gps_lat': 19.076012,
        'gps_lng': 72.877712,
        'handover_ref_no': 'W7DC8J',
        'lot_id': 'KC-MH-2612-ABC12',
        'timestamp': '2026-12-10T10:00:00.000Z',
        'weight_kg': 12.35,
      };

      final sigFull = OfflineHandoverService.signPayload(
        fullPayload,
        OfflineHandoverService.defaultDevSecretKey,
      );
      final sigMin = OfflineHandoverService.signPayload(
        minimalCanonical,
        OfflineHandoverService.defaultDevSecretKey,
      );
      expect(sigFull, equals(sigMin));
    });

    testWidgets('PickupAlertDialog shows weightCategory and all citizen scrap photos',
        (tester) async {
      final pickup = PickupRequestDto(
        id: 'req-p3',
        publicCode: 'PR-MH-2026-P301',
        status: 'CREATED',
        categories: const [],
        photoUrls: const [
          'https://example.com/p1.webp',
          'https://example.com/p2.webp',
        ],
        addressText: 'Dharampeth, Nagpur',
        weightCategory: '20–50 kg',
        latitude: 21.1458,
        longitude: 79.0882,
        estimatedDistanceKm: 0.9,
        createdAt: DateTime.now(),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PickupAlertDialog(
              pickup: pickup,
              audioService: audioService,
              locale: 'en',
              onAccept: () {},
              onDecline: () {},
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.textContaining('20–50 kg'), findsOneWidget);
      expect(find.text('1/2'), findsOneWidget);
      expect(find.text('2/2'), findsOneWidget);
    });

    test('PickupRequestDto.fromJson safely handles nullable fields and /pickups keys', () {
      final dto = PickupRequestDto.fromJson({
        'id': '00000000-0000-0000-0000-000000000099',
        'public_code': 'PR-MH-2026-XYZ123',
        'status': 'CREATED',
        'categories': [],
        'photo_urls': ['https://example.com/p1.jpg'],
        'customer_name': null,
        'citizen_phone': '+919820055555',
        'address_text': 'Rajapeth, Amravati',
        'weight_category': '5–20 kg',
        'preferred_time_slot': 'Immediate (Next 2 Hours)',
        'lat': 20.9320,
        'lng': 77.7523,
        'distance_km': 2.4,
        'created_at': '2026-12-13T00:00:00Z',
      });

      expect(dto.id, '00000000-0000-0000-0000-000000000099');
      expect(dto.customerName, isNull);
      expect(dto.categories, isEmpty);
      expect(dto.photoUrls, ['https://example.com/p1.jpg']);
      expect(dto.citizenPhone, '+919820055555');
      expect(dto.latitude, closeTo(20.9320, 0.0001));
      expect(dto.longitude, closeTo(77.7523, 0.0001));
      expect(dto.estimatedDistanceKm, closeTo(2.4, 0.01));
    });
  });
}
