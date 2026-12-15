import 'dart:convert';
import 'dart:io';
import 'package:drift/drift.dart' as drift;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'package:kabadiwala_mobile/core/audio/audio_service.dart';
import 'package:kabadiwala_mobile/core/haptics/haptic_service.dart';
import 'package:kabadiwala_mobile/core/pdf/pdf_statement_generator.dart';
import 'package:kabadiwala_mobile/core/theme/app_theme.dart';
import 'package:kabadiwala_mobile/data/local_database.dart';
import 'package:kabadiwala_mobile/data/repositories/ledger_repository.dart';
import 'package:kabadiwala_mobile/ui/screens/earnings_screen.dart';

void main() {
  late AppDatabase db;
  late AudioFeedbackService audioService;
  late LedgerRepository ledgerRepo;

  setUp(() {
    HapticService.enableHaptics = false;
    db = AppDatabase.inMemory();
    audioService = AudioFeedbackService(enableAudio: false);
    ledgerRepo = LedgerRepository(db);
  });

  tearDown(() async {
    HapticService.enableHaptics = true;
    audioService.dispose();
    await db.close();
  });

  void configureViewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Future<void> seedTestData() async {
    const collectorId = 'KC-C-TEST01';
    final now = DateTime.now();

    // 1. Seed Recycler
    await db.into(db.cachedRecyclers).insert(
          CachedRecyclersCompanion.insert(
            id: 'REC-ECO-01',
            name: 'EcoRecycle Solutions',
            latitude: 19.0760,
            longitude: 72.8777,
            materialsAcceptedJson: jsonEncode(['PCB', 'Batteries']),
            authorizationNumber: 'CPCB-REC-2024-MH01',
            authorizationBody: 'CPCB',
            authorizationStatus: 'verified',
            authorizationValidTill: now.add(const Duration(days: 365)),
            phone: '+91 98200 99999',
            offeredRatesJson: jsonEncode({'PCB': 420.0}),
            pickupAvailable: const drift.Value(true),
            pickupRadiusKm: const drift.Value(25.0),
            serviceAreaJson: jsonEncode({
              'districts': ['Mumbai']
            }),
            rating: const drift.Value(4.8),
            cachedAt: now,
          ),
        );

    // 2. Seed Transactions
    await db.into(db.localTransactions).insert(
          LocalTransactionsCompanion.insert(
            lotId: 'LOT-PCB-01',
            clientLotUuid: 'uuid-pcb-01',
            collectorId: collectorId,
            category: 'PCB',
            weightKg: 10.0,
            quotedPrice: 4200.0,
            collectionLat: 19.0760,
            collectionLng: 72.8777,
            createdAt: now.subtract(const Duration(minutes: 5)),
            finalPrice: const drift.Value(4200.0),
            recyclerId: const drift.Value('REC-ECO-01'),
            paymentStatus: const drift.Value('cash_received'),
            transactionStatus: const drift.Value('handed_over'),
          ),
        );

    await db.into(db.localTransactions).insert(
          LocalTransactionsCompanion.insert(
            lotId: 'LOT-BATT-02',
            clientLotUuid: 'uuid-batt-02',
            collectorId: collectorId,
            category: 'Batteries',
            weightKg: 20.0,
            quotedPrice: 2400.0,
            collectionLat: 19.0760,
            collectionLng: 72.8777,
            createdAt: now.subtract(const Duration(days: 2)),
            finalPrice: const drift.Value(2400.0),
            recyclerId: const drift.Value('REC-ECO-01'),
            paymentStatus: const drift.Value('pending'),
            transactionStatus: const drift.Value('handed_over'),
          ),
        );

    // 3. Seed Ledger entries
    await db.into(db.localLedger).insert(
          LocalLedgerCompanion.insert(
            id: 'ENTRY-001',
            collectorId: collectorId,
            lotId: const drift.Value('LOT-PCB-01'),
            entryType: 'credit',
            amount: 4200.0,
            paymentMode: const drift.Value('cash_received'),
            description: 'Cash received for 10kg PCB',
            balanceAfter: 4200.0,
            recordedAt: now.subtract(const Duration(minutes: 5)),
          ),
        );

    await db.into(db.localLedger).insert(
          LocalLedgerCompanion.insert(
            id: 'ENTRY-002',
            collectorId: collectorId,
            lotId: const drift.Value('LOT-BATT-02'),
            entryType: 'credit',
            amount: 2400.0,
            paymentMode: const drift.Value('pending'),
            description: 'Pending payment for 20kg Batteries',
            balanceAfter: 6600.0,
            recordedAt: now.subtract(const Duration(days: 2)),
          ),
        );
  }

  group('Earnings Screen & Cash Ledger Tests', () {
    testWidgets(
        '1. Summary tiles display Today, This Week, and This Month in rupees',
        (tester) async {
      configureViewport(tester);
      await seedTestData();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: EarningsScreen(
            db: db,
            collectorId: 'KC-C-TEST01',
            audioService: audioService,
            locale: 'mr',
            ledgerRepository: ledgerRepo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Check Three Summary Tiles
      expect(find.byKey(const Key('tile_today')), findsOneWidget);
      expect(find.byKey(const Key('tile_week')), findsOneWidget);
      expect(find.byKey(const Key('tile_month')), findsOneWidget);

      // Verify amounts: Today = ₹4200 inside tile_today, Week = ₹6600, Month = ₹6600
      expect(
        find.descendant(
            of: find.byKey(const Key('tile_today')),
            matching: find.text('₹4200')),
        findsOneWidget,
      );
      expect(find.text('₹6600'),
          findsNWidgets(2)); // Week and Month both have 6600
    });

    testWidgets(
        '2. Received vs. pending split bar visually reflects proportions',
        (tester) async {
      configureViewport(tester);
      await seedTestData();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: EarningsScreen(
            db: db,
            collectorId: 'KC-C-TEST01',
            audioService: audioService,
            locale: 'mr',
            ledgerRepository: ledgerRepo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('earnings_split_bar')), findsOneWidget);
      expect(find.textContaining('मिळाले: ₹4200'), findsOneWidget);
      expect(find.textContaining('येणे बाकी: ₹2400'), findsOneWidget);
    });

    testWidgets(
        '3. Pending dues section displayed prominently with recycler contact button',
        (tester) async {
      configureViewport(tester);
      await seedTestData();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: EarningsScreen(
            db: db,
            collectorId: 'KC-C-TEST01',
            audioService: audioService,
            locale: 'mr',
            ledgerRepository: ledgerRepo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Pending dues banner
      expect(find.byKey(const Key('pending_dues_section')), findsOneWidget);
      expect(find.textContaining('रक्कम येणे बाकी'), findsOneWidget);
      expect(find.text('₹2400'), findsWidgets);

      // Contact button exists on the pending transaction
      expect(find.byKey(const Key('contact_recycler_button')), findsOneWidget);
    });

    testWidgets(
        '4. One-tap "Mark as Cash Received" updates Drift and enqueues to sync queue',
        (tester) async {
      configureViewport(tester);
      await seedTestData();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: EarningsScreen(
            db: db,
            collectorId: 'KC-C-TEST01',
            audioService: audioService,
            locale: 'mr',
            ledgerRepository: ledgerRepo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Tap Mark as Cash Received on ENTRY-002
      final markCashBtn = find.byKey(const Key('mark_cash_button_ENTRY-002'));
      expect(markCashBtn, findsOneWidget);

      await tester.tap(markCashBtn);
      await tester.pumpAndSettle();

      // 1. Check Drift table was updated to cash_received
      final entry = await (db.select(db.localLedger)
            ..where((l) => l.id.equals('ENTRY-002')))
          .getSingle();
      expect(entry.paymentMode, 'cash_received');

      // 2. Check LocalTransactions was updated to cash_received
      final tx = await (db.select(db.localTransactions)
            ..where((t) => t.lotId.equals('LOT-BATT-02')))
          .getSingle();
      expect(tx.paymentStatus, 'cash_received');

      // 3. Check SyncQueueEntries has record_cash_payment operation
      final queue = await db.select(db.syncQueueEntries).get();
      expect(queue.any((q) => q.action == 'record_cash_payment'), isTrue);

      // 4. In UI, pending button should be gone
      expect(find.byKey(const Key('mark_cash_button_ENTRY-002')), findsNothing);
    });

    testWidgets(
        '5. Optional UPI payment QR is hidden by default and only shows on tap',
        (tester) async {
      configureViewport(tester);
      await seedTestData();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: EarningsScreen(
            db: db,
            collectorId: 'KC-C-TEST01',
            audioService: audioService,
            locale: 'mr',
            ledgerRepository: ledgerRepo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // By default, UPI QR card should NOT be visible (Cash-first!)
      expect(find.byKey(const Key('upi_payment_card')), findsNothing);

      // Tap "UPI पेमेंट" button
      final toggleUpiBtn = find.byKey(const Key('toggle_upi_button'));
      expect(toggleUpiBtn, findsOneWidget);
      await tester.tap(toggleUpiBtn);
      await tester.pumpAndSettle();

      // Now UPI payment card and QR code must be visible
      expect(find.byKey(const Key('upi_payment_card')), findsOneWidget);
      expect(find.byType(QrImageView), findsOneWidget);
      expect(find.textContaining('collector.kabadiwala@upi'), findsOneWidget);
    });

    test(
        '6. Pure-Dart PDF statement generator produces valid PDF bytes and file',
        () async {
      final now = DateTime.now();
      final items = [
        LedgerItemDetail(
          entryId: 'E-01',
          lotId: 'LOT-01',
          category: 'PCB',
          weightKg: 12.5,
          amount: 5250.0,
          paymentStatus: 'cash_received',
          recyclerName: 'EcoRecycle Solutions',
          recordedAt: now,
        ),
      ];

      final file = await PdfStatementGenerator.generateEarningsStatementPdf(
        collectorId: 'KC-C-TEST01',
        statementRefNo: 'STMT-TEST-001',
        fromDate: now.subtract(const Duration(days: 30)),
        toDate: now,
        totalEarned: 5250.0,
        cashReceived: 5250.0,
        pendingAmount: 0.0,
        items: items,
        targetDirectory: Directory.systemTemp,
      );

      expect(await file.exists(), isTrue);
      final bytes = await file.readAsBytes();
      final header = ascii.decode(bytes.sublist(0, 8));
      expect(header, startsWith('%PDF-1.4'));
      expect(bytes.length, greaterThan(200));

      // Clean up test file
      await file.delete();
    });

    test(
        '7. getDetailedOverview strictly deduplicates duplicate ledger entries and deletes redundant rows',
        () async {
      const collectorId = 'KC-C-TEST-DUP';
      final now = DateTime.now();

      // Seed 2 duplicate ledger entries with the exact same lotId
      await db.into(db.localLedger).insert(
            LocalLedgerCompanion.insert(
              id: 'LEDG-DUP-001',
              collectorId: collectorId,
              lotId: const drift.Value('LOT-DUP-1'),
              entryType: 'credit',
              amount: 5000.0,
              paymentMode: const drift.Value('cash_received'),
              description:
                  'Lot Handover payout (LOT-DUP-1) - 5.0 kg Motors_Magnets',
              balanceAfter: 5000.0,
              recordedAt: now.subtract(const Duration(seconds: 2)),
              isSynced: const drift.Value(false),
            ),
          );

      await db.into(db.localLedger).insert(
            LocalLedgerCompanion.insert(
              id: 'LEDG-DUP-002',
              collectorId: collectorId,
              lotId: const drift.Value('LOT-DUP-1'),
              entryType: 'credit',
              amount: 5000.0,
              paymentMode: const drift.Value('cash_received'),
              description:
                  'Lot Handover payout (LOT-DUP-1) - 5.0 kg Motors_Magnets',
              balanceAfter: 10000.0,
              recordedAt: now,
              isSynced: const drift.Value(false),
            ),
          );

      final overview = await ledgerRepo.getDetailedOverview(collectorId);

      // Verify that overview returned only 1 entry for 5000, NOT 2 entries for 10000
      expect(overview.transactions.length, equals(1));
      expect(overview.todayTotal, equals(5000.0));
      expect(overview.receivedAmount, equals(5000.0));
      expect(overview.allTimeTotal, equals(5000.0));

      // Allow background delete future to settle
      await Future<void>.delayed(const Duration(milliseconds: 50));

      // Verify that the duplicate row was self-healed and deleted from SQLite
      final rowsInDb = await (db.select(db.localLedger)
            ..where((l) => l.collectorId.equals(collectorId)))
          .get();
      expect(rowsInDb.length, equals(1));
      expect(rowsInDb.first.id, equals('LEDG-DUP-002'));
    });

    testWidgets(
        'combining 3 saved collector lots writes 1 consolidated lot, caps photos, and marks sources merged',
        (tester) async {
      configureViewport(tester);
      const collectorId = 'KC-C-TEST01';
      final now = DateTime.now();

      // Three active collector lots, each with 2 photos (6 total -> capped at 4).
      const lotIds = ['LOT-CMB-1', 'LOT-CMB-2', 'LOT-CMB-3'];
      const weights = [2.0, 3.0, 4.0];
      for (var i = 0; i < lotIds.length; i++) {
        await db.into(db.localTransactions).insert(
              LocalTransactionsCompanion.insert(
                lotId: lotIds[i],
                clientLotUuid: 'uuid-${lotIds[i]}',
                collectorId: collectorId,
                category: 'PCB',
                weightKg: weights[i],
                quotedPrice: weights[i] * 100,
                collectionLat: 19.0760,
                collectionLng: 72.8777,
                createdAt: now.subtract(Duration(minutes: i + 1)),
                transactionStatus: const drift.Value('draft'),
                isSynced: const drift.Value(false),
              ),
            );

        await db.into(db.localTraceability).insert(
              LocalTraceabilityCompanion.insert(
                id: 'TRACE-${lotIds[i]}',
                lotId: lotIds[i],
                photoHashesJson:
                    jsonEncode(['h${i}a', 'h${i}b', 'h0a']), // h0a repeats
                weightKg: weights[i],
                timestamp: now,
                gpsLat: 19.0760,
                gpsLng: 72.8777,
                handoverRefNo: 'HO-${lotIds[i]}',
                qrPayload: 'kc://lot/${lotIds[i]}',
                recordHash: 'rh-${lotIds[i]}',
                prevHash: 'rh-prev-${lotIds[i]}',
                createdAt: now,
              ),
            );

        await db.into(db.syncQueueEntries).insert(
              SyncQueueEntriesCompanion.insert(
                clientTxId: 'uuid-${lotIds[i]}',
                collectorId: collectorId,
                action: 'create_lot',
                payloadJson: '{}',
                clientTimestamp: now,
                createdAt: now,
              ),
            );
      }

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: EarningsScreen(
            db: db,
            collectorId: collectorId,
            audioService: audioService,
            locale: 'en',
            ledgerRepository: ledgerRepo,
            showAppBar: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Switch to the "My Created Lots" tab.
      await tester.tap(find.textContaining('My Lots').first);
      await tester.pumpAndSettle();

      // Select all three lots.
      for (final id in lotIds) {
        final cb = find.byKey(Key('lot_select_checkbox_$id'));
        expect(cb, findsOneWidget, reason: 'checkbox for $id must render');
        await tester.ensureVisible(cb);
        await tester.pumpAndSettle();
        await tester.tap(cb);
        await tester.pumpAndSettle();
      }

      // The sticky combine bar appears with the summed weight 9.0 kg.
      expect(find.byKey(const Key('combine_lots_action_bar')), findsOneWidget);
      expect(find.textContaining('Combine into 1 Lot'), findsOneWidget);
      expect(find.textContaining('9.0 kg'), findsWidgets);

      await tester.ensureVisible(find.byKey(const Key('btn_combine_lots')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn_combine_lots')));
      await tester.pumpAndSettle(const Duration(seconds: 2));

      // Exactly one new consolidated lot, with summed weight 9.0 kg.
      final allLots = await db.select(db.localTransactions).get();
      final merged = allLots.where((l) => l.lotId.contains('-MRG')).toList();
      expect(merged, hasLength(1),
          reason: 'combine must create exactly ONE consolidated lot');
      expect(merged.single.weightKg, 9.0);
      expect(merged.single.category, 'PCB');
      expect(merged.single.notes, contains('Combined 3 lots'));
      expect(merged.single.notes, contains('LOT-CMB-1'));
      expect(merged.single.notes, contains('LOT-CMB-3'));

      // One outbox entry for the consolidated lot; source rows superseded.
      final outbox = await db.select(db.syncQueueEntries).get();
      final mergedOutbox =
          outbox.where((q) => q.clientTxId == merged.single.lotId).toList();
      expect(mergedOutbox, hasLength(1));

      // Photos deduplicated across sources and capped at 4. The consolidated
      // lot is still a draft, so its photo hashes ride in the outbox payload
      // (a LocalTraceability row is only written at handover time).
      final mergedPayload =
          jsonDecode(mergedOutbox.single.payloadJson) as Map<String, dynamic>;
      final hashes = (mergedPayload['photo_hashes'] as List).cast<String>();
      expect(hashes.length, lessThanOrEqualTo(4));
      expect(hashes.toSet().length, hashes.length,
          reason: 'photo hashes must be deduplicated');
      for (final id in lotIds) {
        expect(outbox.where((q) => q.clientTxId == 'uuid-$id'), isEmpty,
            reason: 'pending outbox row for $id must be removed');
      }

      // All three source lots are marked merged and leave the active list.
      for (final id in lotIds) {
        final src = allLots.firstWhere((l) => l.lotId == id);
        expect(src.transactionStatus, 'merged');
      }
    });
  });
}
