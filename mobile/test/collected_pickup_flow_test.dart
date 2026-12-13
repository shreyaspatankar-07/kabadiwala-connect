import 'dart:convert';
import 'package:drift/drift.dart' hide isNull;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kabadiwala_mobile/core/audio/audio_service.dart';
import 'package:kabadiwala_mobile/core/haptics/haptic_service.dart';
import 'package:kabadiwala_mobile/data/local_database.dart';
import 'package:kabadiwala_mobile/ui/screens/add_lot_screen.dart';
import 'package:kabadiwala_mobile/ui/screens/earnings_screen.dart';
import 'package:kabadiwala_mobile/ui/widgets/pickup_alert_dialog.dart';
import 'package:kabadiwala_mobile/data/models/pickup_request_model.dart';

void main() {
  late AppDatabase db;
  late AudioFeedbackService audio;

  setUp(() {
    HapticService.enableHaptics = false;
    db = AppDatabase.inMemory();
    audio = AudioFeedbackService();
  });

  tearDown(() async {
    await db.close();
  });

  testWidgets('Accepted PickupAlertDialog shows Save to My Collected Lots button',
      (WidgetTester tester) async {
    final pickup = PickupRequestDto(
      id: 'pk-1',
      publicCode: 'PR-MH-2026-SAVE1',
      status: 'ACCEPTED',
      categories: const ['PCB'],
      photoUrls: const ['https://example.com/scrap.jpg'],
      addressText: 'Rajapeth, Amravati',
      latitude: 20.9320,
      longitude: 77.7523,
      citizenPhone: '+919820012345',
      customerName: 'Asha Patil',
      weightCategory: '5–20 kg',
      preferredTimeSlot: 'Immediate',
      createdAt: DateTime.now(),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PickupAlertDialog(
            pickup: pickup,
            audioService: audio,
            locale: 'en',
            onAccept: () {},
            onDecline: () {},
            onArrived: () {},
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Save to My Collected Lots'), findsOneWidget);
  });

  testWidgets(
      'Collected pickup appears in Saved Lots as In Possession and opens pre-filled AddLotScreen',
      (WidgetTester tester) async {
    await db.into(db.collectedPickups).insert(
          CollectedPickupsCompanion.insert(
            id: 'pk-saved-01',
            publicCode: 'PR-MH-2026-SAVE2',
            collectorId: 'KC-C-TEST',
            customerName: const Value('Ramesh Kulkarni'),
            citizenPhone: const Value('+919820099999'),
            addressText: const Value('Camp Road, Amravati'),
            latitude: 20.9320,
            longitude: 77.7523,
            photoUrlsJson: jsonEncode(['https://example.com/p1.jpg', 'https://example.com/p2.jpg']),
            categoriesJson: jsonEncode(['Cables']),
            primaryCategory: 'Cables',
            weightCategory: const Value('5–20 kg'),
            status: const Value('in_possession'),
            collectedAt: DateTime.now(),
          ),
        );

    await tester.pumpWidget(
      MaterialApp(
        home: EarningsScreen(
          db: db,
          audioService: audio,
          collectorId: 'KC-C-TEST',
          locale: 'en',
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Switch to My Lots / Saved Lots tab (tab index 1)
    await tester.tap(find.textContaining('My Lots').first);
    await tester.pumpAndSettle();

    expect(find.text('In Possession • Not Offered to Recycler'), findsOneWidget);
    expect(find.text('Create New Lot'), findsOneWidget);

    final createBtn =
        find.byKey(const Key('btn_create_lot_from_pickup_pk-saved-01'));
    await tester.ensureVisible(createBtn);
    await tester.tap(createBtn);
    await tester.pumpAndSettle();

    expect(find.byType(AddLotScreen), findsOneWidget);
    // Pre-populated 2 photos and pickup address from collected pickup
    expect(find.byKey(const Key('btn_preview_photo_0')), findsOneWidget);
    expect(find.byKey(const Key('btn_preview_photo_1')), findsOneWidget);
    expect(find.textContaining('Camp Road, Amravati'), findsOneWidget);
  });
}
