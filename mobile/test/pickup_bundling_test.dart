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
  String photoUrlsJson = '[]',
  String? notes,
  String? customerName,
}) {
  return CollectedPickup(
    id: id,
    publicCode: code,
    collectorId: 'KC-C-COLLECTOR',
    photoUrlsJson: photoUrlsJson,
    categoriesJson: '["$category"]',
    primaryCategory: category,
    latitude: 19.6967,
    longitude: 72.7699,
    weightCategory: weightCategory,
    collectedWeightKg: weightKg,
    customerName: customerName,
    notes: notes,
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
      expect(selection.combinedPhotoPaths, isEmpty);
      expect(selection.itemSummaries, isEmpty);
      expect(selection.combinedManifestNote, isEmpty);
    });

    test('aggregates photos across pickups, deduplicated', () {
      final selection = BundledPickupSelection.fromPickups([
        _pickup(
          id: 'a',
          code: 'KC-P-1',
          category: 'PCB',
          weightKg: 1,
          photoUrlsJson: '["a1.jpg","shared.jpg"]',
        ),
        _pickup(
          id: 'b',
          code: 'KC-P-2',
          category: 'PCB',
          weightKg: 2,
          photoUrlsJson: '["shared.jpg","b1.jpg"]',
        ),
      ]);

      // `shared.jpg` appears on both pickups but is carried only once.
      expect(selection.combinedPhotoPaths, ['a1.jpg', 'shared.jpg', 'b1.jpg']);
    });

    test('caps combined photos at 4 and skips blank/invalid entries', () {
      final selection = BundledPickupSelection.fromPickups([
        _pickup(
          id: 'a',
          code: 'KC-P-1',
          category: 'PCB',
          weightKg: 1,
          photoUrlsJson: '["a1.jpg","  ","a2.jpg"]',
        ),
        _pickup(
          id: 'b',
          code: 'KC-P-2',
          category: 'PCB',
          weightKg: 2,
          photoUrlsJson: '["b1.jpg","b2.jpg","b3.jpg"]',
        ),
        _pickup(
          id: 'c',
          code: 'KC-P-3',
          category: 'PCB',
          weightKg: 3,
          photoUrlsJson: 'not-json',
        ),
      ]);

      expect(selection.combinedPhotoPaths.length,
          BundledPickupSelection.maxPhotos);
      expect(selection.combinedPhotoPaths,
          ['a1.jpg', 'a2.jpg', 'b1.jpg', 'b2.jpg']);
    });

    test('builds itemSummaries and combinedManifestNote from notes and weight',
        () {
      final selection = BundledPickupSelection.fromPickups([
        _pickup(
          id: 'a',
          code: 'KC-P-1',
          category: 'PCB',
          weightKg: 1.5,
          customerName: 'Sunita',
          notes: 'old laptop, cables',
        ),
        _pickup(
          id: 'b',
          code: 'KC-P-2',
          category: 'PCB',
          weightKg: 2.0,
          notes: 'broken mixer',
        ),
      ]);

      expect(selection.itemSummaries, [
        '#KC-P-1 • Sunita • PCB • 1.5 kg • old laptop, cables',
        '#KC-P-2 • PCB • 2.0 kg • broken mixer',
      ]);
      expect(
        selection.combinedManifestNote,
        '#KC-P-1 • Sunita • PCB • 1.5 kg • old laptop, cables\n'
        '#KC-P-2 • PCB • 2.0 kg • broken mixer',
      );
      // The manifest carries every pickup's note, so nothing is lost.
      expect(selection.combinedManifestNote, contains('old laptop, cables'));
      expect(selection.combinedManifestNote, contains('broken mixer'));
      expect(selection.totalWeightKg, 3.5);
    });

    test('omits blank notes and nameless pickups from the summary', () {
      final selection = BundledPickupSelection.fromPickups([
        _pickup(
            id: 'a',
            code: 'KC-P-1',
            category: 'CRT',
            weightKg: 4,
            notes: '   '),
      ]);

      expect(selection.itemSummaries.single, '#KC-P-1 • CRT • 4.0 kg');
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

    testWidgets('pre-fills bundled photos, manifest card and saves ONE lot',
        (tester) async {
      final selection = BundledPickupSelection.fromPickups([
        _pickup(
          id: 'a',
          code: 'KC-P-1',
          category: 'PCB',
          weightKg: 1.5,
          customerName: 'Sunita',
          notes: 'old laptop, cables',
          photoUrlsJson: '["p1.jpg","p2.jpg"]',
        ),
        _pickup(
          id: 'b',
          code: 'KC-P-2',
          category: 'PCB',
          weightKg: 2.0,
          notes: 'broken mixer',
          photoUrlsJson: '["p3.jpg"]',
        ),
      ]);

      await pumpAddLot(tester, selection);

      // All three photos are carried over from the individual pickups.
      expect(selection.combinedPhotoPaths, ['p1.jpg', 'p2.jpg', 'p3.jpg']);

      // Manifest card lists every bundled pickup with its notes.
      expect(find.byKey(const Key('bundled_manifest_card')), findsOneWidget);
      expect(find.text('Bundled Lot Manifest (2 Pickups)'), findsOneWidget);
      expect(find.textContaining('old laptop, cables'), findsOneWidget);
      expect(find.textContaining('broken mixer'), findsOneWidget);
      expect(find.textContaining('3 / 4'), findsOneWidget);

      // Save exactly one unified lot for the whole bundle.
      final saveButton = find.byKey(const Key('save_offline_lot_button'));
      await tester.ensureVisible(saveButton);
      await tester.pumpAndSettle();
      await tester.tap(saveButton);
      await tester.pumpAndSettle(const Duration(seconds: 2));

      // A contextual safety nudge may gate the save; acknowledge it.
      final ack = find.byKey(const Key('btn_acknowledge_nudge_proceed'));
      if (ack.evaluate().isNotEmpty) {
        await tester.tap(ack);
        await tester.pumpAndSettle(const Duration(seconds: 2));
      }

      final lots = await lotRepo.getOfflineLots();
      expect(lots, hasLength(1),
          reason: 'bundle must save ONE lot, not one per pickup');
      expect(lots.single.weightKg, 3.5);
      expect(lots.single.category, 'PCB');
      expect(lots.single.notes, contains('old laptop, cables'));
      expect(lots.single.notes, contains('broken mixer'));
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
