import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kabadiwala_mobile/core/audio/audio_service.dart';
import 'package:kabadiwala_mobile/core/haptics/haptic_service.dart';
import 'package:kabadiwala_mobile/core/models/bundled_pickup_selection.dart';
import 'package:kabadiwala_mobile/core/theme/app_theme.dart';
import 'package:kabadiwala_mobile/data/local_database.dart';
import 'package:kabadiwala_mobile/data/repositories/lot_repository.dart';
import 'package:kabadiwala_mobile/data/repositories/price_repository.dart';
import 'package:kabadiwala_mobile/ui/screens/add_lot_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

CollectedPickup _pickup({
  required String id,
  required String code,
  required String category,
  double? weightKg,
  String? weightCategory,
}) {
  return CollectedPickup(
    id: id,
    publicCode: code,
    collectorId: 'KC-C-COLLECTOR',
    photoUrlsJson: '[]',
    categoriesJson: '["$category"]',
    primaryCategory: category,
    latitude: 19.6967,
    longitude: 72.7699,
    weightCategory: weightCategory,
    collectedWeightKg: weightKg,
    status: 'in_possession',
    collectedAt: DateTime(2026, 4, 10),
  );
}

void main() {
  group('BundledPickupSelection aggregation', () {
    test('sums explicit weights and keeps a uniform category', () {
      final selection = BundledPickupSelection.fromPickups([
        _pickup(id: 'a', code: 'KC-P-1', category: 'PCB', weightKg: 3.0),
        _pickup(id: 'b', code: 'KC-P-2', category: 'PCB', weightKg: 5.5),
      ]);

      expect(selection.pickupIds, ['a', 'b']);
      expect(selection.pickupCodes, ['KC-P-1', 'KC-P-2']);
      expect(selection.totalWeightKg, 8.5);
      expect(selection.uniformCategory, 'PCB');
      expect(selection.count, 2);
      expect(selection.codesLabel, 'KC-P-1, KC-P-2');
    });

    test('treats casing/underscore variants as the same category', () {
      final selection = BundledPickupSelection.fromPickups([
        _pickup(
            id: 'a', code: 'KC-P-1', category: 'Mixed_Plastics', weightKg: 2),
        _pickup(
            id: 'b', code: 'KC-P-2', category: 'mixed plastics', weightKg: 4),
      ]);

      expect(selection.uniformCategory, 'Mixed_Plastics');
      expect(selection.totalWeightKg, 6.0);
    });

    test('leaves uniformCategory null when categories differ', () {
      final selection = BundledPickupSelection.fromPickups([
        _pickup(id: 'a', code: 'KC-P-1', category: 'PCB', weightKg: 2),
        _pickup(id: 'b', code: 'KC-P-2', category: 'CRT', weightKg: 4),
      ]);

      expect(selection.uniformCategory, isNull);
      expect(selection.totalWeightKg, 6.0);
    });

    test('falls back to the weight bracket midpoint when no weight captured',
        () {
      final selection = BundledPickupSelection.fromPickups([
        _pickup(
          id: 'a',
          code: 'KC-P-1',
          category: 'PCB',
          weightCategory: '5-20 kg',
        ),
        _pickup(
          id: 'b',
          code: 'KC-P-2',
          category: 'PCB',
          weightCategory: '50+ kg',
        ),
      ]);

      expect(selection.totalWeightKg, 62.5);
    });

    test('empty selection is empty and has no uniform category', () {
      final selection = BundledPickupSelection.fromPickups(const []);

      expect(selection.isEmpty, isTrue);
      expect(selection.totalWeightKg, 0);
      expect(selection.uniformCategory, isNull);
    });
  });

  group('AddLotScreen bundled pre-fill', () {
    late AppDatabase db;
    late LotRepository lotRepo;
    late PriceRepository priceRepo;
    late AudioFeedbackService audioService;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      HapticService.enableHaptics = false;
      db = AppDatabase.inMemory();
      lotRepo = LotRepository(db);
      priceRepo = PriceRepository(db);
      audioService = AudioFeedbackService(enableAudio: false);
    });

    tearDown(() async {
      await db.close();
    });

    Future<void> pumpAddLot(
      WidgetTester tester,
      BundledPickupSelection selection,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: AddLotScreen(
            audioService: audioService,
            lotRepository: lotRepo,
            priceRepository: priceRepo,
            locale: 'en',
            bundledPickups: selection,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
    }

    testWidgets('pre-fills weight and uniform category from bundled pickups',
        (tester) async {
      final selection = BundledPickupSelection.fromPickups([
        _pickup(id: 'a', code: 'KC-P-1', category: 'PCB', weightKg: 3.0),
        _pickup(id: 'b', code: 'KC-P-2', category: 'PCB', weightKg: 5.5),
      ]);

      await pumpAddLot(tester, selection);

      // Badge shows the bundle size, codes and combined weight.
      expect(find.byKey(const Key('bundled_pickup_badge')), findsOneWidget);
      expect(find.text('Bundled Pickups (2)'), findsOneWidget);
      expect(find.textContaining('KC-P-1, KC-P-2'), findsOneWidget);
      expect(find.textContaining('8.5 kg'), findsWidgets);
    });

    testWidgets('no badge is rendered when no pickups are bundled',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: AddLotScreen(
            audioService: audioService,
            lotRepository: lotRepo,
            priceRepository: priceRepo,
            locale: 'en',
          ),
        ),
      );
      await tester.pump();

      expect(find.byKey(const Key('bundled_pickup_badge')), findsNothing);
    });
  });
}
