import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';

import '../auth/session_service.dart';
import '../config/app_config.dart';
import '../../data/local_database.dart';

class HandoverInitiateResult {
  const HandoverInitiateResult({
    required this.lotId,
    required this.handoverRefNo,
    required this.qrPayload,
    required this.signature,
    required this.timestamp,
    required this.weightKg,
  });

  final String lotId;
  final String handoverRefNo;
  final String qrPayload;
  final String signature;
  final DateTime timestamp;
  final double weightKg;
}

class HandoverConfirmResult {
  const HandoverConfirmResult({
    required this.lotId,
    required this.handoverRefNo,
    required this.transactionStatus,
    required this.isDisputed,
    required this.measuredWeightKg,
    required this.originalWeightKg,
    required this.finalPrice,
    required this.recordHash,
    this.disputeReason,
  });

  final String lotId;
  final String handoverRefNo;
  final String transactionStatus;
  final bool isDisputed;
  final double measuredWeightKg;
  final double originalWeightKg;
  final double finalPrice;
  final String recordHash;
  final String? disputeReason;
}

class OfflineHandoverService {
  OfflineHandoverService(this._db, {this.secretKey = defaultDevSecretKey});

  final AppDatabase _db;
  final String secretKey;
  final Uuid _uuid = const Uuid();

  static const String defaultDevSecretKey = 'dev_secret_key_change_in_production_e9f2a8c14b';
  static const String _refCharset = '23456789ABCDEFGHJKLMNPQRSTUVWXYZ';
  static const double defaultTolerancePercent = 10.0;

  /// Generates a unique 6-character uppercase reference code omitting ambiguous symbols.
  static String generateShortCode([Random? rng]) {
    final r = rng ?? Random();
    return List.generate(6, (_) => _refCharset[r.nextInt(_refCharset.length)]).join();
  }

  static const List<String> canonicalHmacKeys = [
    'lot_id',
    'handover_ref_no',
    'weight_kg',
    'gps_lat',
    'gps_lng',
    'timestamp',
  ];

  /// Deterministic HMAC-SHA256 signature over canonical sorted JSON payload.
  /// Matches backend HandoverService.sign_payload exactly.
  static String signPayload(Map<String, dynamic> payload, String key) {
    final canonical = <String, dynamic>{};
    final sortedKeys = List<String>.from(canonicalHmacKeys)..sort();
    for (final k in sortedKeys) {
      if (!payload.containsKey(k) || payload[k] == null) continue;
      final raw = payload[k];
      if (k == 'weight_kg') {
        final numVal = raw is num ? raw.toDouble() : double.tryParse(raw.toString()) ?? 0.0;
        canonical[k] = (numVal * 100).round() / 100;
      } else if (k == 'gps_lat' || k == 'gps_lng') {
        final numVal = raw is num ? raw.toDouble() : double.tryParse(raw.toString()) ?? 0.0;
        canonical[k] = (numVal * 1000000).round() / 1000000;
      } else {
        canonical[k] = raw.toString();
      }
    }
    final serialized = jsonEncode(canonical);

    final hmacSha256 = Hmac(sha256, utf8.encode(key));
    final digest = hmacSha256.convert(utf8.encode(serialized));
    return digest.toString();
  }

  /// Verifies HMAC signature on raw QR JSON payload.
  static bool verifyPayloadSignature(String qrPayloadJson, {String key = defaultDevSecretKey}) {
    try {
      final parsed = jsonDecode(qrPayloadJson) as Map<String, dynamic>;
      final signature = parsed['signature'] as String?;
      if (signature == null || signature.isEmpty) return false;

      final expected = signPayload(parsed, key);
      return expected.toLowerCase() == signature.toLowerCase();
    } catch (_) {
      return false;
    }
  }

  /// Returns an already-persisted handover code & QR payload for [lotId] from Drift SQLite,
  /// or null if handover has not yet been initiated for this lot.
  Future<HandoverInitiateResult?> getExistingHandover(String lotId) async {
    final txRow = await (_db.select(_db.localTransactions)
          ..where((t) => t.lotId.equals(lotId)))
        .getSingleOrNull();
    final traceRow = await (_db.select(_db.localTraceability)
          ..where((t) => t.lotId.equals(lotId))
          ..orderBy([(t) => OrderingTerm.desc(t.createdAt)])
          ..limit(1))
        .getSingleOrNull();

    final code = traceRow?.handoverRefNo ?? txRow?.handoverCode;
    final qr = traceRow?.qrPayload ?? txRow?.qrPayload;
    if (code == null || code.isEmpty || qr == null || qr.isEmpty) {
      return null;
    }
    String sig = '';
    try {
      final parsed = jsonDecode(qr) as Map<String, dynamic>;
      sig = parsed['signature']?.toString() ?? '';
    } catch (_) {}

    return HandoverInitiateResult(
      lotId: lotId,
      handoverRefNo: code,
      qrPayload: qr,
      signature: sig,
      timestamp: traceRow?.timestamp ?? txRow?.createdAt ?? DateTime.now().toUtc(),
      weightKg: traceRow?.weightKg ?? txRow?.weightKg ?? 0.0,
    );
  }

  /// Checks whether the persisted handover for [lotId] is already synced to cloud.
  Future<bool> isHandoverSynced(String lotId) async {
    final traceRow = await (_db.select(_db.localTraceability)
          ..where((t) => t.lotId.equals(lotId))
          ..orderBy([(t) => OrderingTerm.desc(t.createdAt)])
          ..limit(1))
        .getSingleOrNull();
    return traceRow?.isSynced ?? false;
  }

  /// Initiates handover offline: generates unique short code ONCE, creates HMAC-signed QR, and updates Drift.
  /// If a handover code & QR already exist for [lotId], returns them without regenerating.
  Future<HandoverInitiateResult> initiateHandover({
    required String lotId,
    required double weightKg,
    required List<String> photoHashes,
    required double gpsLat,
    required double gpsLng,
    String? collectorId,
    String? recyclerId,
    DateTime? timestamp,
    ValueChanged<bool>? onSyncComplete,
  }) async {
    final existing = await getExistingHandover(lotId);
    if (existing != null) {
      final alreadySynced = await isHandoverSynced(lotId);
      if (alreadySynced) {
        onSyncComplete?.call(true);
      } else {
        unawaited(
          retryHandoverSync(existing.handoverRefNo, recyclerId: recyclerId)
              .then((ok) => onSyncComplete?.call(ok)),
        );
      }
      return existing;
    }

    final effectiveCollectorId = collectorId ??
        await SessionService.getCollectorId() ??
        await SessionService.getOrCreateCollectorId();
    final now = timestamp ?? DateTime.now().toUtc();
    final refNo = generateShortCode();
    final collectorHash =
        sha256.convert(utf8.encode(effectiveCollectorId)).toString().substring(0, 16);

    // Look up local transaction to include real category and quoted price in payload
    final txQuery = _db.select(_db.localTransactions)..where((t) => t.lotId.equals(lotId));
    final lotTx = await txQuery.getSingleOrNull();

    final payloadMap = {
      'collector_id_hash': collectorHash,
      'gps_lat': (gpsLat * 1000000).round() / 1000000,
      'gps_lng': (gpsLng * 1000000).round() / 1000000,
      'handover_ref_no': refNo,
      'lot_id': lotId,
      if (recyclerId != null && recyclerId.isNotEmpty) 'recycler_id': recyclerId,
      'category': lotTx?.category ?? 'Cables',
      'quoted_price': lotTx?.quotedPrice ?? 1550.0,
      'photo_hashes': photoHashes,
      'timestamp': now.toIso8601String(),
      'weight_kg': (weightKg * 100).round() / 100,
    };

    final signature = signPayload(payloadMap, secretKey);
    payloadMap['signature'] = signature;
    final qrPayloadStr = jsonEncode(payloadMap);

    // Initial record hash
    final prevHash = '0' * 64;
    final recordHash = sha256.convert(utf8.encode('$qrPayloadStr:$prevHash')).toString();

    // 1. Insert into LocalTraceability
    await _db.into(_db.localTraceability).insert(
          LocalTraceabilityCompanion.insert(
            id: _uuid.v4(),
            lotId: lotId,
            photoHashesJson: jsonEncode(photoHashes),
            weightKg: weightKg,
            timestamp: now,
            gpsLat: gpsLat,
            gpsLng: gpsLng,
            handoverRefNo: refNo,
            qrPayload: qrPayloadStr,
            recyclerConfirmation: const Value(false),
            downstreamStatus: const Value('received'),
            recordHash: recordHash,
            prevHash: prevHash,
            isSynced: const Value(false),
            createdAt: now,
          ),
        );

    // 2. Update LocalTransactions status to 'handover_pending' and persist handoverCode + qrPayload
    await (_db.update(_db.localTransactions)..where((t) => t.lotId.equals(lotId))).write(
      LocalTransactionsCompanion(
        transactionStatus: const Value('handover_pending'),
        handoverCode: Value(refNo),
        qrPayload: Value(qrPayloadStr),
        recyclerId: recyclerId != null ? Value(recyclerId) : const Value.absent(),
      ),
    );

    // 3. Enqueue to SyncQueueEntries
    final syncClientTxId = _uuid.v4();
    await _db.into(_db.syncQueueEntries).insert(
          SyncQueueEntriesCompanion.insert(
            clientTxId: syncClientTxId,
            collectorId: effectiveCollectorId,
            action: 'record_handover',
            payloadJson: qrPayloadStr,
            clientTimestamp: now,
            createdAt: now,
            status: const Value('pending'),
          ),
        );

    // 4. Fire non-blocking immediate live sync push if online (lot + handover)
    unawaited(
      _tryLiveServerPush(
        refNo: refNo,
        collectorId: effectiveCollectorId,
        lotId: lotId,
        clientLotUuid: lotTx?.clientLotUuid ?? lotId,
        recyclerId: recyclerId,
        payload: payloadMap,
        qrPayloadStr: qrPayloadStr,
        syncClientTxId: syncClientTxId,
      ).then((ok) => onSyncComplete?.call(ok)),
    );

    return HandoverInitiateResult(
      lotId: lotId,
      handoverRefNo: refNo,
      qrPayload: qrPayloadStr,
      signature: signature,
      timestamp: now,
      weightKg: weightKg,
    );
  }

  /// Retries pushing an offline-queued handover record to the backend.
  Future<bool> retryHandoverSync(String handoverRefNo, {String? recyclerId}) async {
    final trace = await (_db.select(_db.localTraceability)
          ..where((t) => t.handoverRefNo.equals(handoverRefNo)))
        .getSingleOrNull();
    if (trace == null) return false;
    final txRow = await (_db.select(_db.localTransactions)
          ..where((t) => t.lotId.equals(trace.lotId)))
        .getSingleOrNull();
    final collectorId = txRow?.collectorId ??
        await SessionService.getCollectorId() ??
        await SessionService.getOrCreateCollectorId();
    final payload = jsonDecode(trace.qrPayload) as Map<String, dynamic>;
    final effectiveRecycler = recyclerId ?? txRow?.recyclerId ?? payload['recycler_id']?.toString();
    if (effectiveRecycler != null && effectiveRecycler.isNotEmpty) {
      payload['recycler_id'] = effectiveRecycler;
    }
    return _tryLiveServerPush(
      refNo: handoverRefNo,
      collectorId: collectorId,
      lotId: trace.lotId,
      clientLotUuid: txRow?.clientLotUuid ?? trace.lotId,
      recyclerId: effectiveRecycler,
      payload: payload,
      qrPayloadStr: trace.qrPayload,
    );
  }

  Future<bool> _tryLiveServerPush({
    required String refNo,
    required String collectorId,
    required String lotId,
    required String clientLotUuid,
    required String? recyclerId,
    required Map<String, dynamic> payload,
    required String qrPayloadStr,
    String? syncClientTxId,
  }) async {
    final urlsToTry = [
      AppConfig.apiBaseUrl,
      ...AppConfig.candidateUrls,
    ];
    final headers = await SessionService.getAuthHeaders();
    for (final base in urlsToTry.toSet()) {
      try {
        // Step A: Push lot first so recycler's Matched Lots has it with recycler_id
        await http
            .post(
              Uri.parse('$base/lots'),
              headers: headers,
              body: jsonEncode({
                'lot_id': lotId,
                'client_lot_id': clientLotUuid,
                if (recyclerId != null && recyclerId.isNotEmpty) 'recycler_id': recyclerId,
                'category': payload['category'] ?? 'PCB',
                'weight_kg': payload['weight_kg'] ?? 1.0,
                'quoted_price': payload['quoted_price'] ?? 0.0,
                'collection_lat': payload['gps_lat'] ?? 19.0760,
                'collection_lng': payload['gps_lng'] ?? 72.8777,
                'photo_hashes': payload['photo_hashes'] ?? <String>[],
                'created_at_utc': payload['timestamp'],
              }),
            )
            .timeout(const Duration(seconds: 15));

        // Step B: Push handover record directly to POST /handover
        final handoverRes = await http
            .post(
              Uri.parse('$base/handover'),
              headers: headers,
              body: jsonEncode({
                'lot_id': lotId,
                'short_code': refNo,
                if (recyclerId != null && recyclerId.isNotEmpty) 'recycler_id': recyclerId,
                'collector_id': collectorId,
                'category': payload['category'] ?? 'PCB',
                'weight_kg': payload['weight_kg'] ?? 1.0,
                'quoted_price': payload['quoted_price'] ?? 0.0,
                'gps_lat': payload['gps_lat'] ?? 19.0760,
                'gps_lng': payload['gps_lng'] ?? 72.8777,
                'photo_hashes': payload['photo_hashes'] ?? <String>[],
                'timestamp': payload['timestamp'],
                'qr_payload': qrPayloadStr,
                'signature': payload['signature'],
              }),
            )
            .timeout(const Duration(seconds: 15));

        if (handoverRes.statusCode == 200 || handoverRes.statusCode == 201) {
          await (_db.update(_db.localTraceability)
                ..where((t) => t.handoverRefNo.equals(refNo)))
              .write(const LocalTraceabilityCompanion(isSynced: Value(true)));
          await (_db.update(_db.localTransactions)
                ..where((t) => t.lotId.equals(lotId)))
              .write(const LocalTransactionsCompanion(isSynced: Value(true)));
          if (syncClientTxId != null) {
            await (_db.update(_db.syncQueueEntries)
                  ..where((s) => s.clientTxId.equals(syncClientTxId)))
                .write(const SyncQueueEntriesCompanion(status: Value('completed')));
          }
          debugPrint('[OfflineHandoverService] Live push succeeded → $base for ref $refNo');
          return true;
        }
      } catch (e) {
        debugPrint('[OfflineHandoverService] Live push error on $base: $e');
      }
    }
    return false;
  }

  /// Polls backend for the latest recycler/collector confirmation state of [handoverRefNo].
  Future<Map<String, dynamic>?> fetchRemoteHandoverStatus(String handoverRefNo) async {
    final cleanCode = handoverRefNo.trim().toUpperCase();
    final urlsToTry = [AppConfig.apiBaseUrl, ...AppConfig.candidateUrls];
    final headers = await SessionService.getAuthHeaders();

    for (final base in urlsToTry.toSet()) {
      for (final path in ['verify/$cleanCode', 'handover/lookup/$cleanCode']) {
        try {
          final res = await http
              .get(Uri.parse('$base/$path'), headers: headers)
              .timeout(const Duration(seconds: 10));
          if (res.statusCode == 200) {
            final data = jsonDecode(res.body) as Map<String, dynamic>;
            final lotId = data['lot_id']?.toString();
            final recyclerConfirmed = data['recycler_confirmed'] == true;
            final finalPrice = (data['final_price'] as num?)?.toDouble();
            if (lotId != null && lotId.isNotEmpty) {
              await (_db.update(_db.localTransactions)
                    ..where((t) => t.lotId.equals(lotId)))
                  .write(
                LocalTransactionsCompanion(
                  recyclerConfirmed: Value(recyclerConfirmed),
                  finalPrice: finalPrice != null
                      ? Value(finalPrice)
                      : const Value.absent(),
                ),
              );
            }
            return data;
          }
        } catch (_) {}
      }
    }
    return null;
  }

  /// Collector confirms handover verification & payment received -> Double Confirmed / Settled.
  Future<bool> collectorConfirmSettlement(String lotId) async {
    await (_db.update(_db.localTransactions)..where((t) => t.lotId.equals(lotId)))
        .write(
      const LocalTransactionsCompanion(
        collectorConfirmed: Value(true),
        transactionStatus: Value('confirmed'),
      ),
    );

    final urlsToTry = [AppConfig.apiBaseUrl, ...AppConfig.candidateUrls];
    final headers = await SessionService.getAuthHeaders();
    for (final base in urlsToTry.toSet()) {
      try {
        final res = await http
            .post(
              Uri.parse('$base/handover/$lotId/collector-confirm'),
              headers: headers,
            )
            .timeout(const Duration(seconds: 12));
        if (res.statusCode == 200 || res.statusCode == 201) {
          await (_db.update(_db.localTransactions)
                ..where((t) => t.lotId.equals(lotId)))
              .write(const LocalTransactionsCompanion(isSynced: Value(true)));
          return true;
        }
      } catch (e) {
        debugPrint('[OfflineHandoverService] collectorConfirm error on $base: $e');
      }
    }
    return false;
  }

  /// Confirms handover offline by scanning QR or typing 6-char ref code.
  Future<HandoverConfirmResult> confirmHandover({
    required double measuredWeightKg,
    required double finalPrice,
    String? handoverRefNo,
    String? qrPayload,
    String recyclerId = 'REC-TEST-AUTH-01',
    double tolerancePercent = defaultTolerancePercent,
  }) async {
    String? targetRef = handoverRefNo;

    if (qrPayload != null && qrPayload.isNotEmpty) {
      if (!verifyPayloadSignature(qrPayload, key: secretKey)) {
        throw StateError('Invalid or tampered QR signature.');
      }
      final parsed = jsonDecode(qrPayload) as Map<String, dynamic>;
      targetRef = parsed['handover_ref_no'] as String?;
    }

    if (targetRef == null || targetRef.isEmpty) {
      throw ArgumentError('Either handoverRefNo or valid qrPayload must be supplied.');
    }

    // Look up LocalTraceability
    final query = _db.select(_db.localTraceability)
      ..where((t) => t.handoverRefNo.equals(targetRef!));
    final traceRow = await query.getSingleOrNull();

    if (traceRow == null) {
      throw StateError('Handover record $targetRef not found in local database.');
    }

    if (traceRow.recyclerConfirmation) {
      throw StateError('Replay attack detected: handover $targetRef is already confirmed.');
    }

    final origWeight = traceRow.weightKg;
    final delta = (measuredWeightKg - origWeight).abs() / (origWeight > 0 ? origWeight : 1.0);
    final isDisputed = delta > (tolerancePercent / 100.0);
    final disputeReason = isDisputed
        ? 'Weight mismatch of ${(delta * 100).toStringAsFixed(1)}% exceeds tolerance of ${tolerancePercent.toStringAsFixed(0)}% (collector: ${origWeight.toStringAsFixed(1)} kg, recycler: ${measuredWeightKg.toStringAsFixed(1)} kg)'
        : null;

    final txStatus = isDisputed ? 'disputed' : 'handed_over';
    final now = DateTime.now().toUtc();

    // Hash chain
    final newRecordHash = sha256
        .convert(utf8.encode(
            '${traceRow.qrPayload}:${traceRow.prevHash}:$measuredWeightKg:$finalPrice:$recyclerId:${now.toIso8601String()}'))
        .toString();

    await _db.transaction(() async {
      // Update LocalTraceability
      await (_db.update(_db.localTraceability)..where((t) => t.handoverRefNo.equals(targetRef!)))
          .write(
        LocalTraceabilityCompanion(
          recyclerConfirmation: const Value(true),
          confirmedAt: Value(now),
          confirmedBy: Value(recyclerId),
          downstreamStatus: const Value('received'),
          recordHash: Value(newRecordHash),
          isSynced: const Value(false),
        ),
      );

      // 1. Fetch associated LocalTransaction
      final txRow = await (_db.select(_db.localTransactions)
            ..where((t) => t.lotId.equals(traceRow.lotId)))
          .getSingleOrNull();

      final effectiveCollectorId = txRow?.collectorId ??
          await SessionService.getCollectorId() ??
          await SessionService.getOrCreateCollectorId();

      final paymentStatus = isDisputed ? 'pending' : 'cash_received';

      // 2. Update LocalTransactions
      await (_db.update(_db.localTransactions)..where((t) => t.lotId.equals(traceRow.lotId))).write(
        LocalTransactionsCompanion(
          transactionStatus: Value(txStatus),
          paymentStatus: Value(paymentStatus),
          finalPrice: Value(finalPrice),
          handoverAt: Value(now),
          recyclerId: Value(recyclerId),
          anomalyFlag: Value(isDisputed),
          anomalyReason: Value(disputeReason),
          isSynced: const Value(false),
        ),
      );

      // 3. Create or update Financial LocalLedger Entry for Collector
      final lastEntries = await (_db.select(_db.localLedger)
            ..where((l) => l.collectorId.equals(effectiveCollectorId))
            ..orderBy([(l) => OrderingTerm.desc(l.recordedAt)])
            ..limit(1))
          .get();
      final lastBalance = lastEntries.isNotEmpty ? lastEntries.first.balanceAfter : 0.0;
      final newBalance = lastBalance + finalPrice;

      final category = txRow?.category ?? 'E-Waste';
      final desc = isDisputed
          ? 'Lot Handover payout pending (Disputed) - ${measuredWeightKg.toStringAsFixed(1)} kg $category'
          : 'Lot Handover payout (${traceRow.lotId}) - ${measuredWeightKg.toStringAsFixed(1)} kg $category';

      final existingLedger = await (_db.select(_db.localLedger)
            ..where((l) => l.lotId.equals(traceRow.lotId)))
          .getSingleOrNull();

      if (existingLedger == null) {
        await _db.into(_db.localLedger).insert(
              LocalLedgerCompanion.insert(
                id: _uuid.v4(),
                collectorId: effectiveCollectorId,
                lotId: Value(traceRow.lotId),
                entryType: 'credit',
                amount: finalPrice,
                paymentMode: Value(paymentStatus),
                description: desc,
                balanceAfter: newBalance,
                recordedAt: now,
                isSynced: const Value(false),
              ),
            );
      } else {
        await (_db.update(_db.localLedger)..where((l) => l.id.equals(existingLedger.id))).write(
          LocalLedgerCompanion(
            amount: Value(finalPrice),
            paymentMode: Value(paymentStatus),
            description: Value(desc),
            balanceAfter: Value(newBalance),
            recordedAt: Value(now),
            isSynced: const Value(false),
          ),
        );
      }

      // 4. Enqueue confirm sync with correct collector ID
      await _db.into(_db.syncQueueEntries).insert(
            SyncQueueEntriesCompanion.insert(
              clientTxId: _uuid.v4(),
              collectorId: effectiveCollectorId,
              action: 'record_handover',
              payloadJson: jsonEncode({
                'handover_ref_no': targetRef,
                'lot_id': traceRow.lotId,
                'collector_id': effectiveCollectorId,
                'measured_weight_kg': measuredWeightKg,
                'final_price': finalPrice,
                'recycler_id': recyclerId,
                'confirmed_at': now.toIso8601String(),
                'transaction_status': txStatus,
                'payment_status': paymentStatus,
                'is_disputed': isDisputed,
                'dispute_reason': disputeReason,
                'record_hash': newRecordHash,
              }),
              clientTimestamp: now,
              createdAt: now,
              status: const Value('pending'),
            ),
          );
    });

    return HandoverConfirmResult(
      lotId: traceRow.lotId,
      handoverRefNo: targetRef,
      transactionStatus: txStatus,
      isDisputed: isDisputed,
      disputeReason: disputeReason,
      measuredWeightKg: measuredWeightKg,
      originalWeightKg: origWeight,
      finalPrice: finalPrice,
      recordHash: newRecordHash,
    );
  }
}
