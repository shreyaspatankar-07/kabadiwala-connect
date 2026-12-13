import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/auth/session_service.dart';
import '../../core/config/app_config.dart';
import '../local_database.dart';
import '../repositories/price_repository.dart';

enum SyncStatus { offline, onlineIdle, syncing, error }

class SyncEngineState {
  const SyncEngineState({
    required this.status,
    required this.pendingQueueCount,
    this.lastSyncedAt,
    this.lastError,
  });

  final SyncStatus status;
  final int pendingQueueCount;
  final DateTime? lastSyncedAt;
  final String? lastError;

  bool get isOnline => status != SyncStatus.offline;
  bool get isSyncing => status == SyncStatus.syncing;
}

class SyncEngine {
  SyncEngine({
    required AppDatabase db,
    http.Client? httpClient,
    Connectivity? connectivity,
    String? serverBaseUrl,
  })  : _db = db,
        _http = httpClient ?? http.Client(),
        _connectivity = connectivity ?? Connectivity(),
        serverBaseUrl = serverBaseUrl ?? AppConfig.apiBaseUrl {
    _initConnectivityListener();
    _initRealtimePriceSubscription();
  }

  final AppDatabase _db;
  final http.Client _http;
  final Connectivity _connectivity;
  final String serverBaseUrl;

  List<String> get _candidateUrls {
    final list = <String>[serverBaseUrl];
    for (final url in AppConfig.candidateUrls) {
      if (!list.contains(url)) {
        list.add(url);
      }
    }
    return list;
  }

  final _stateController = StreamController<SyncEngineState>.broadcast();
  Stream<SyncEngineState> get stateStream => _stateController.stream;

  SyncEngineState _currentState = const SyncEngineState(
    status: SyncStatus.onlineIdle,
    pendingQueueCount: 0,
  );
  SyncEngineState get currentState => _currentState;

  StreamSubscription<ConnectivityResult>? _connectivitySub;
  RealtimeChannel? _pricesRealtimeChannel;
  Timer? _backoffTimer;
  int _consecutiveFailures = 0;
  bool _isDisposed = false;

  Future<bool> _checkNetworkAvailable() async {
    try {
      final connectivityResult = await _connectivity.checkConnectivity();
      if (connectivityResult != ConnectivityResult.none) {
        return true;
      }
    } catch (_) {}
    try {
      final lookup = await InternetAddress.lookup('google.com')
          .timeout(const Duration(seconds: 2));
      if (lookup.isNotEmpty && lookup[0].rawAddress.isNotEmpty) {
        return true;
      }
    } catch (_) {}
    return false;
  }

  void _initConnectivityListener() {
    try {
      if (Platform.environment.containsKey('FLUTTER_TEST')) return;
    } catch (_) {}
    _checkInitialConnectivity();
    _connectivitySub = _connectivity.onConnectivityChanged.listen((result) {
      _handleConnectivityResult(result);
    });
  }

  void _initRealtimePriceSubscription() {
    try {
      if (Platform.environment.containsKey('FLUTTER_TEST')) return;
    } catch (_) {}
    if (!AppConfig.isSupabaseConfigured) return;

    try {
      final client = Supabase.instance.client;
      _pricesRealtimeChannel = client
          .channel('mobile-prices-sync')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'prices',
            callback: (payload) async {
              final record = payload.newRecord;
              if (record.isNotEmpty) {
                await _upsertPriceRecord(record);
              }
            },
          )
          .subscribe();
    } catch (e) {
      debugPrint('[SyncEngine] Supabase Realtime prices subscription skipped: $e');
    }
  }

  Future<void> _upsertPriceRecord(Map<String, dynamic> p) async {
    try {
      final id = p['id']?.toString() ?? '';
      final rawCat = p['category']?.toString() ?? 'PCB';
      final category = PriceRepository.normalizeCategory(rawCat);
      final buyingPrice = (p['buying_price'] as num?)?.toDouble();
      if (buyingPrice == null || buyingPrice <= 0) return;
      final district = p['district']?.toString() ?? 'Palghar';
      final recordedAt = DateTime.tryParse(p['recorded_at']?.toString() ?? '') ?? DateTime.now();
      final sellingQuoted = (p['selling_quoted_price'] as num? ?? buyingPrice).toDouble();
      final marketMin = (p['market_min'] as num? ?? buyingPrice * 0.9).toDouble();
      final marketMax = (p['market_max'] as num? ?? buyingPrice * 1.1).toDouble();

      final cacheKey = 'PRICE-${district.toUpperCase()}-$category';
      await _db.into(_db.cachedPrices).insertOnConflictUpdate(
            CachedPricesCompanion.insert(
              id: cacheKey,
              category: category,
              subCategory: Value(p['sub_category']?.toString()),
              district: district,
              latitude: (p['latitude'] as num?)?.toDouble() ?? 19.6967,
              longitude: (p['longitude'] as num?)?.toDouble() ?? 72.7699,
              recordedAt: recordedAt,
              buyingPrice: buyingPrice,
              sellingQuotedPrice: sellingQuoted,
              marketMin: marketMin,
              marketMax: marketMax,
              source: Value(p['source']?.toString() ?? 'server_sync'),
              createdAt: DateTime.now(),
            ),
          );

      if (id.isNotEmpty && id != cacheKey) {
        await _db.into(_db.cachedPrices).insertOnConflictUpdate(
              CachedPricesCompanion.insert(
                id: id,
                category: category,
                subCategory: Value(p['sub_category']?.toString()),
                district: district,
                latitude: (p['latitude'] as num?)?.toDouble() ?? 19.6967,
                longitude: (p['longitude'] as num?)?.toDouble() ?? 72.7699,
                recordedAt: recordedAt,
                buyingPrice: buyingPrice,
                sellingQuotedPrice: sellingQuoted,
                marketMin: marketMin,
                marketMax: marketMax,
                source: Value(p['source']?.toString() ?? 'server_sync'),
                createdAt: DateTime.now(),
              ),
            );
      }
    } catch (e) {
      debugPrint('[SyncEngine] Failed upserting price record: $e');
    }
  }

  Future<void> _checkInitialConnectivity() async {
    final hasNet = await _checkNetworkAvailable();
    if (!hasNet) {
      _updateState(SyncStatus.offline);
    } else {
      _updateState(SyncStatus.onlineIdle);
      unawaited(triggerSync());
    }
  }

  void _handleConnectivityResult(ConnectivityResult result) async {
    final isConnected = result != ConnectivityResult.none || await _checkNetworkAvailable();
    if (!isConnected) {
      _updateState(SyncStatus.offline);
    } else {
      _updateState(SyncStatus.onlineIdle);
      unawaited(triggerSync());
    }
  }

  void _updateState(
    SyncStatus status, {
    String? error,
    DateTime? lastSyncedAt,
  }) async {
    final pendingCount = await getPendingCount();
    _currentState = SyncEngineState(
      status: status,
      pendingQueueCount: pendingCount,
      lastSyncedAt: lastSyncedAt ?? _currentState.lastSyncedAt,
      lastError: error,
    );
    if (!_isDisposed) {
      _stateController.add(_currentState);
    }
  }

  Future<int> getPendingCount() async {
    final count = countAll();
    final query = _db.selectOnly(_db.syncQueueEntries)
      ..addColumns([count])
      ..where(_db.syncQueueEntries.status.equals('pending'));
    final result = await query.map((row) => row.read(count)).getSingle();
    return result ?? 0;
  }

  Future<void> triggerSync() async {
    if (_currentState.status == SyncStatus.syncing) return;

    final hasNet = await _checkNetworkAvailable();
    if (!hasNet) {
      _updateState(SyncStatus.offline);
      return;
    }

    _updateState(SyncStatus.syncing);

    try {
      await _pushPendingQueue();
      await _pullServerUpdates();

      _consecutiveFailures = 0;
      _updateState(SyncStatus.onlineIdle, lastSyncedAt: DateTime.now());
    } catch (e) {
      _consecutiveFailures++;
      final errorMsg = e.toString();
      _updateState(SyncStatus.error, error: errorMsg);
      _scheduleBackoffRetry();
    }
  }

  Future<void> _pushPendingQueue() async {
    final pendingEntries = await (_db.select(_db.syncQueueEntries)
          ..where((e) => e.status.equals('pending'))
          ..orderBy([(e) => OrderingTerm.asc(e.createdAt)])
          ..limit(50))
        .get();

    if (pendingEntries.isEmpty) return;

    final operations = pendingEntries.map((e) {
      return {
        'client_tx_id': e.clientTxId,
        'action': e.action,
        'payload': jsonDecode(e.payloadJson),
        'client_timestamp': e.clientTimestamp.toIso8601String(),
      };
    }).toList();

    final headers = await SessionService.getAuthHeaders();
    bool pushSucceeded = false;
    Exception? lastException;

    for (final base in _candidateUrls) {
      try {
        final response = await _http
            .post(
              Uri.parse('$base/sync/push'),
              headers: headers,
              body: jsonEncode({'operations': operations}),
            )
            .timeout(const Duration(seconds: 8));

        if (response.statusCode == 200 || response.statusCode == 201) {
          for (final entry in pendingEntries) {
            await (_db.update(_db.syncQueueEntries)
                  ..where((e) => e.clientTxId.equals(entry.clientTxId)))
                .write(const SyncQueueEntriesCompanion(
              status: Value('completed'),
            ));

            await (_db.update(_db.localTransactions)
                  ..where((t) => t.clientLotUuid.equals(entry.clientTxId)))
                .write(LocalTransactionsCompanion(
              isSynced: const Value(true),
              syncedAt: Value(DateTime.now()),
            ));
          }
          pushSucceeded = true;
          break;
        }
      } catch (e) {
        lastException = e is Exception ? e : Exception(e.toString());
      }
    }

    if (!pushSucceeded && lastException != null) {
      throw lastException;
    }
  }

  Future<void> _pullServerUpdates() async {
    final headers = await SessionService.getAuthHeaders();
    final activeCollectorId = await SessionService.getOrCreateCollectorId();

    for (final base in _candidateUrls) {
      try {
        final response = await _http
            .get(
              Uri.parse('$base/sync/pull?since=2026-01-01T00:00:00Z'),
              headers: headers,
            )
            .timeout(const Duration(seconds: 8));

        if (response.statusCode == 200) {
          final data = jsonDecode(response.body) as Map<String, dynamic>;

          // 1. Prices
          final prices = data['prices'] as List<dynamic>? ?? [];
          for (final item in prices) {
            if (item is Map<String, dynamic>) {
              await _upsertPriceRecord(item);
            }
          }

          // 2. Materials catalog
          final materials = data['materials'] as List<dynamic>? ?? [];
          for (final m in materials) {
            if (m is! Map<String, dynamic>) continue;
            await _db.into(_db.localMaterials).insertOnConflictUpdate(
                  LocalMaterialsCompanion.insert(
                    id: m['id'].toString(),
                    category: PriceRepository.normalizeCategory(
                        m['category']?.toString() ?? 'Other'),
                    subCategory: m['sub_category']?.toString() ?? 'Standard',
                    description: m['description']?.toString() ?? '',
                    imageRef: Value(m['image_ref']?.toString()),
                    approxWeightKg: (m['approx_weight_kg'] as num?)?.toDouble() ?? 1.0,
                    condition: m['condition']?.toString() ?? 'broken',
                    sourceType: m['source_type']?.toString() ?? 'household',
                    estimatedValue: (m['estimated_value'] as num?)?.toDouble() ?? 0.0,
                    createdAt:
                        DateTime.tryParse(m['created_at']?.toString() ?? '') ?? DateTime.now(),
                    updatedAt:
                        DateTime.tryParse(m['updated_at']?.toString() ?? '') ?? DateTime.now(),
                  ),
                );
          }

          // 3. Recyclers directory
          final recyclers = data['recyclers'] as List<dynamic>? ?? [];
          if (recyclers.isNotEmpty) {
            await _db.delete(_db.cachedRecyclers).go();
          }
          for (final r in recyclers) {
            if (r is! Map<String, dynamic>) continue;
            await _db.into(_db.cachedRecyclers).insertOnConflictUpdate(
                  CachedRecyclersCompanion.insert(
                    id: r['id'].toString(),
                    name: r['name']?.toString() ?? 'Authorized Recycler',
                    latitude: (r['latitude'] as num?)?.toDouble() ?? 0.0,
                    longitude: (r['longitude'] as num?)?.toDouble() ?? 0.0,
                    materialsAcceptedJson: jsonEncode(r['materials_accepted'] ?? []),
                    authorizationNumber:
                        r['authorization_number']?.toString() ?? r['id'].toString(),
                    authorizationBody: r['authorization_body']?.toString() ?? 'CPCB',
                    authorizationStatus: r['authorization_status']?.toString() ?? 'verified',
                    authorizationValidTill:
                        DateTime.tryParse(r['authorization_valid_till']?.toString() ?? '') ??
                            DateTime.now().add(const Duration(days: 365)),
                    phone: r['phone']?.toString() ?? '',
                    offeredRatesJson: jsonEncode(r['offered_rates'] ?? {}),
                    pickupAvailable: Value(r['pickup_available'] == true),
                    pickupRadiusKm: Value((r['pickup_radius_km'] as num?)?.toDouble() ?? 0.0),
                    serviceAreaJson: jsonEncode(r['service_area'] ?? {}),
                    rating: Value((r['rating'] as num?)?.toDouble() ?? 0.0),
                    cachedAt: DateTime.now(),
                  ),
                );
          }

          // 4. Collector's synced lots (including recycler_confirmed updates)
          final myLots = data['my_lots'] as List<dynamic>? ?? [];
          for (final l in myLots) {
            if (l is! Map<String, dynamic>) continue;
            final lotId = l['lot_id']?.toString();
            if (lotId == null || lotId.isEmpty) continue;
            final existingTx = await (_db.select(_db.localTransactions)
                  ..where((t) => t.lotId.equals(lotId)))
                .getSingleOrNull();
            final remoteCode = l['handover_ref_no']?.toString();
            final serverCollectorId = l['collector_id']?.toString() ?? '';
            final resolvedCollectorId = existingTx?.collectorId.isNotEmpty == true
                ? existingTx!.collectorId
                : (serverCollectorId.isNotEmpty ? serverCollectorId : activeCollectorId);

            await _db.into(_db.localTransactions).insertOnConflictUpdate(
                  LocalTransactionsCompanion.insert(
                    lotId: lotId,
                    clientLotUuid: l['client_lot_id']?.toString() ??
                        existingTx?.clientLotUuid ??
                        lotId,
                    collectorId: resolvedCollectorId,
                    category: PriceRepository.normalizeCategory(
                        l['category']?.toString() ?? existingTx?.category ?? 'Other'),
                    weightKg: (l['weight_kg'] as num?)?.toDouble() ??
                        existingTx?.weightKg ??
                        0.0,
                    quotedPrice: (l['quoted_price'] as num?)?.toDouble() ??
                        existingTx?.quotedPrice ??
                        0.0,
                    finalPrice: Value(
                      (l['final_price'] as num?)?.toDouble() ?? existingTx?.finalPrice,
                    ),
                    recyclerId: Value(
                      l['recycler_id']?.toString() ?? existingTx?.recyclerId,
                    ),
                    handoverCode: Value(
                      (remoteCode != null && remoteCode.isNotEmpty)
                          ? remoteCode
                          : existingTx?.handoverCode,
                    ),
                    qrPayload: Value(existingTx?.qrPayload),
                    collectorConfirmed: Value(
                      (l['collector_confirmed'] == true) ||
                          (existingTx?.collectorConfirmed ?? false),
                    ),
                    recyclerConfirmed: Value(
                      (l['recycler_confirmed'] == true) ||
                          (existingTx?.recyclerConfirmed ?? false),
                    ),
                    collectionLat: (l['collection_lat'] as num?)?.toDouble() ??
                        existingTx?.collectionLat ??
                        0.0,
                    collectionLng: (l['collection_lng'] as num?)?.toDouble() ??
                        existingTx?.collectionLng ??
                        0.0,
                    handoverLat: Value(
                      (l['handover_lat'] as num?)?.toDouble() ?? existingTx?.handoverLat,
                    ),
                    handoverLng: Value(
                      (l['handover_lng'] as num?)?.toDouble() ?? existingTx?.handoverLng,
                    ),
                    createdAt: DateTime.tryParse(l['created_at']?.toString() ?? '') ??
                        existingTx?.createdAt ??
                        DateTime.now(),
                    handoverAt: Value(
                      DateTime.tryParse(l['handover_at']?.toString() ?? '') ??
                          existingTx?.handoverAt,
                    ),
                    paymentStatus: Value(
                      l['payment_status']?.toString() ??
                          existingTx?.paymentStatus ??
                          'pending',
                    ),
                    transactionStatus: Value(
                      l['transaction_status']?.toString() ??
                          existingTx?.transactionStatus ??
                          'draft',
                    ),
                    anomalyFlag: Value(l['anomaly_flag'] == true),
                    anomalyReason: Value(l['anomaly_reason']?.toString()),
                    isSynced: const Value(true),
                    syncedAt: Value(DateTime.now()),
                  ),
                );
          }

          // 5. Collector's ledger entries
          final myLedger = data['my_ledger'] as List<dynamic>? ?? [];
          for (final entry in myLedger) {
            if (entry is! Map<String, dynamic>) continue;
            final entryId = entry['id']?.toString();
            if (entryId == null || entryId.isEmpty) continue;
            await _db.into(_db.localLedger).insertOnConflictUpdate(
                  LocalLedgerCompanion.insert(
                    id: entryId,
                    collectorId: entry['collector_id']?.toString() ?? activeCollectorId,
                    lotId: Value(entry['lot_id']?.toString()),
                    entryType: entry['entry_type']?.toString() ?? 'credit',
                    amount: (entry['amount'] as num?)?.toDouble() ?? 0.0,
                    paymentMode: Value(entry['payment_mode']?.toString() ?? 'pending'),
                    description: entry['description']?.toString() ?? '',
                    balanceAfter: (entry['balance_after'] as num?)?.toDouble() ?? 0.0,
                    recordedAt:
                        DateTime.tryParse(entry['recorded_at']?.toString() ?? '') ?? DateTime.now(),
                    isSynced: const Value(true),
                  ),
                );
          }

          break;
        }
      } catch (e) {
        debugPrint('[SyncEngine] Pull failed on $base (using offline cache): $e');
      }
    }
  }

  void _scheduleBackoffRetry() {
    _backoffTimer?.cancel();
    try {
      if (Platform.environment.containsKey('FLUTTER_TEST')) return;
    } catch (_) {}
    if (_currentState.status == SyncStatus.offline) return;

    final delaySeconds = min(60, pow(2, min(_consecutiveFailures, 6)).toInt());
    final jitter = Random().nextInt(3);
    final duration = Duration(seconds: delaySeconds + jitter);

    _backoffTimer = Timer(duration, () {
      triggerSync();
    });
  }

  void dispose() {
    _isDisposed = true;
    _connectivitySub?.cancel();
    _pricesRealtimeChannel?.unsubscribe();
    _backoffTimer?.cancel();
    _stateController.close();
  }
}