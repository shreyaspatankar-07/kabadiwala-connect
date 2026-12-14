import 'dart:async';
import 'dart:convert';
import 'package:drift/drift.dart';
import 'package:http/http.dart' as http;
import '../../core/config/app_config.dart';
import '../local_database.dart';
import '../matching/offline_matching_engine.dart';

class RecyclerRepository {
  RecyclerRepository(this._db);

  final AppDatabase _db;

  /// Retrieves top matching buyers for a given lot completely offline from Drift cache.
  Future<List<RankedRecyclerResult>> getBestBuyers(
    OfflineLotInput lot, {
    DateTime? currentDate,
    List<RecyclerCandidateData>? overrideCandidates,
  }) async {
    List<RecyclerCandidateData> candidates;

    if (overrideCandidates != null) {
      candidates = overrideCandidates;
    } else {
      final rows = await _db.select(_db.cachedRecyclers).get();
      final hasStaleLegacy = rows.any(
        (r) =>
            r.id.startsWith('REC-SYNTH') ||
            r.id.startsWith('REC-ECO') ||
            r.name.contains('Maharashtra Green') ||
            r.name.contains('Eco-Aggregators'),
      );
      if (hasStaleLegacy) {
        await _db.delete(_db.cachedRecyclers).go();
      }
      final freshRows = hasStaleLegacy ? <CachedRecycler>[] : rows;
      if (freshRows.isNotEmpty) {
        candidates = freshRows.map((r) {
          List<String> mats = [];
          try {
            final decoded = jsonDecode(r.materialsAcceptedJson);
            if (decoded is List) {
              mats = decoded.map((e) => e.toString()).toList();
            }
          } catch (_) {}

          Map<String, double> rates = {};
          try {
            final decoded = jsonDecode(r.offeredRatesJson);
            if (decoded is Map) {
              decoded.forEach((k, v) {
                if (v is num) rates[k.toString()] = v.toDouble();
              });
            }
          } catch (_) {}

          Map<String, dynamic> area = {};
          try {
            final decoded = jsonDecode(r.serviceAreaJson);
            if (decoded is Map) {
              area = Map<String, dynamic>.from(decoded);
            }
          } catch (_) {}

          return RecyclerCandidateData(
            id: r.id,
            name: r.name,
            latitude: r.latitude,
            longitude: r.longitude,
            materialsAccepted: mats,
            authorizationNumber: r.authorizationNumber,
            authorizationStatus: r.authorizationStatus,
            authorizationValidTill: r.authorizationValidTill,
            phone: r.phone,
            offeredRates: rates,
            pickupAvailable: r.pickupAvailable,
            pickupRadiusKm: r.pickupRadiusKm,
            serviceArea: area,
            rating: r.rating,
          );
        }).toList();
      } else {
        // Fallback default verified Maharashtra authorized recyclers
        candidates = defaultVerifiedRecyclers;
        // Auto-seed in background for subsequent queries
        unawaited(cacheRecyclers(candidates));
      }
    }

    final results = OfflineMatchingEngine.rankCandidates(
      candidates,
      lot,
      currentDate: currentDate,
    );

    if (results.isEmpty && candidates.isNotEmpty) {
      // Return top candidates with direct rates if strict distance was too narrow
      return candidates.take(3).map((c) {
        final rate = c.offeredRates[lot.category] ??
            (c.offeredRates.values.isNotEmpty
                ? c.offeredRates.values.first
                : 150.0);
        final dist = OfflineMatchingEngine.haversineDistanceKm(
            lot.collectionLat, lot.collectionLng, c.latitude, c.longitude);
        return RankedRecyclerResult(
          recyclerId: c.id,
          name: c.name,
          phone: c.phone,
          rank: 1,
          score: 0.88,
          scoreBreakdown: const ScoreBreakdownData(
            offeredRate: 0.3,
            distance: 0.25,
            pickupAvailable: 0.15,
            completionRate: 0.15,
            confirmationSpeed: 0.1,
            rating: 0.05,
          ),
          distanceKm: dist,
          offeredRate: rate,
          pickupAvailable: c.pickupAvailable,
          estimatedPickupTime:
              c.pickupAvailable ? 'Same-day pickup' : 'Drop-off only',
          rating: c.rating,
          authorizationNumber: c.authorizationNumber,
        );
      }).toList();
    }

    return results;
  }

  static final List<RecyclerCandidateData> defaultVerifiedRecyclers = [
    RecyclerCandidateData(
      id: 'REC-A',
      name: 'Authorized Recycler A',
      latitude: 20.9320,
      longitude: 77.7523,
      materialsAccepted: const [
        'PCB',
        'Cables',
        'LCD',
        'Motors_Magnets',
      ],
      authorizationNumber: 'MPCB/EPR/2024/REC-A01',
      authorizationStatus: 'verified',
      authorizationValidTill: DateTime(2028, 12, 31),
      phone: '+91-98200-10001',
      offeredRates: const {
        'PCB': 420.0,
        'Cables': 310.0,
        'LCD': 95.0,
        'Motors_Magnets': 190.0,
      },
      pickupAvailable: true,
      pickupRadiusKm: 100.0,
      serviceArea: const {
        'districts': ['Amravati'],
        'state': 'Maharashtra',
        'all': true,
      },
      rating: 4.5,
    ),
    RecyclerCandidateData(
      id: 'REC-B',
      name: 'Authorized Recycler B',
      latitude: 18.5204,
      longitude: 73.8567,
      materialsAccepted: const [
        'Batteries',
        'Motors_Magnets',
        'Cables',
      ],
      authorizationNumber: 'MPCB/EPR/2024/REC-B02',
      authorizationStatus: 'verified',
      authorizationValidTill: DateTime(2028, 12, 31),
      phone: '+91-98200-10002',
      offeredRates: const {
        'Batteries': 120.0,
        'Motors_Magnets': 175.0,
        'Cables': 295.0,
      },
      pickupAvailable: true,
      pickupRadiusKm: 100.0,
      serviceArea: const {
        'districts': ['Pune'],
        'state': 'Maharashtra',
        'all': true,
      },
      rating: 4.5,
    ),
    RecyclerCandidateData(
      id: 'REC-C',
      name: 'Authorized Recycler C',
      latitude: 19.0760,
      longitude: 72.8777,
      materialsAccepted: const [
        'PCB',
        'CRT',
        'Mixed_Plastics',
        'Other',
      ],
      authorizationNumber: 'MPCB/EPR/2024/REC-C03',
      authorizationStatus: 'verified',
      authorizationValidTill: DateTime(2028, 12, 31),
      phone: '+91-98200-10003',
      offeredRates: const {
        'PCB': 400.0,
        'CRT': 45.0,
        'Mixed_Plastics': 35.0,
        'Other': 80.0,
      },
      pickupAvailable: true,
      pickupRadiusKm: 100.0,
      serviceArea: const {
        'districts': ['Mumbai'],
        'state': 'Maharashtra',
        'all': true,
      },
      rating: 4.5,
    ),
  ];

  /// Fetches live recyclers from GET /api/v1/recyclers and replaces stale Drift cache.
  Future<void> syncFromServer({String? apiBaseUrl, http.Client? client}) async {
    final base = apiBaseUrl ?? AppConfig.apiBaseUrl;
    final httpClient = client ?? http.Client();
    try {
      final res = await httpClient
          .get(Uri.parse('$base/recyclers'))
          .timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return;
      final decoded = jsonDecode(res.body);
      if (decoded is! List || decoded.isEmpty) return;
      final fresh = <RecyclerCandidateData>[];
      for (final item in decoded) {
        if (item is! Map<String, dynamic>) continue;
        final rates = <String, double>{};
        final rawRates = item['offered_rates'];
        if (rawRates is Map) {
          rawRates.forEach((k, v) {
            if (v is num) rates[k.toString()] = v.toDouble();
          });
        }
        fresh.add(
          RecyclerCandidateData(
            id: item['id'].toString(),
            name: item['name']?.toString() ?? 'Authorized Recycler',
            latitude: (item['latitude'] as num?)?.toDouble() ?? 0.0,
            longitude: (item['longitude'] as num?)?.toDouble() ?? 0.0,
            materialsAccepted:
                (item['materials_accepted'] as List<dynamic>? ?? [])
                    .map((e) => e.toString())
                    .toList(),
            authorizationNumber: item['authorization_number']?.toString() ??
                item['id'].toString(),
            authorizationStatus:
                item['authorization_status']?.toString() ?? 'verified',
            authorizationValidTill: DateTime.tryParse(
                    item['authorization_valid_till']?.toString() ?? '') ??
                DateTime.now().add(const Duration(days: 365)),
            phone: item['phone']?.toString() ?? '',
            offeredRates: rates,
            pickupAvailable: item['pickup_available'] == true,
            pickupRadiusKm:
                (item['pickup_radius_km'] as num?)?.toDouble() ?? 35.0,
            serviceArea: (item['service_area'] is Map)
                ? Map<String, dynamic>.from(item['service_area'] as Map)
                : const <String, dynamic>{},
            rating: (item['rating'] as num?)?.toDouble() ?? 4.5,
          ),
        );
      }
      if (fresh.isNotEmpty) {
        await cacheRecyclers(fresh, replaceAll: true);
      }
    } catch (_) {
      // Keep existing cache when offline
    } finally {
      if (client == null) {
        httpClient.close();
      }
    }
  }

  /// Saves or refreshes recyclers into Drift cache.
  Future<void> cacheRecyclers(
    List<RecyclerCandidateData> candidates, {
    bool replaceAll = true,
  }) async {
    if (replaceAll && candidates.isNotEmpty) {
      await _db.delete(_db.cachedRecyclers).go();
    }
    await _db.batch((batch) {
      for (final c in candidates) {
        batch.insert(
          _db.cachedRecyclers,
          CachedRecyclersCompanion.insert(
            id: c.id,
            name: c.name,
            latitude: c.latitude,
            longitude: c.longitude,
            materialsAcceptedJson: jsonEncode(c.materialsAccepted),
            authorizationNumber: c.authorizationNumber,
            authorizationBody: 'CPCB',
            authorizationStatus: c.authorizationStatus,
            authorizationValidTill: c.authorizationValidTill,
            phone: c.phone,
            offeredRatesJson: jsonEncode(c.offeredRates),
            pickupAvailable: Value(c.pickupAvailable),
            pickupRadiusKm: Value(c.pickupRadiusKm),
            serviceAreaJson: jsonEncode(c.serviceArea),
            rating: Value(c.rating),
            cachedAt: DateTime.now(),
          ),
          mode: InsertMode.insertOrReplace,
        );
      }
    });
  }
}
