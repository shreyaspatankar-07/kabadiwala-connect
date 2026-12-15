import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/audio/audio_service.dart';
import '../../core/auth/session_service.dart';
import '../../core/config/app_config.dart';
import '../models/pickup_request_model.dart';
import '../../main.dart';

class PickupDispatchState {
  final List<PickupRequestDto> nearbyPickups;
  final PickupRequestDto? activePickup;
  final PickupRequestDto? latestNewPickup;
  final bool isLoading;
  final String? errorMessage;
  final Set<String> dismissedPickupIds;

  const PickupDispatchState({
    this.nearbyPickups = const [],
    this.activePickup,
    this.latestNewPickup,
    this.isLoading = false,
    this.errorMessage,
    this.dismissedPickupIds = const {},
  });

  PickupDispatchState copyWith({
    List<PickupRequestDto>? nearbyPickups,
    PickupRequestDto? activePickup,
    PickupRequestDto? latestNewPickup,
    bool clearLatestNewPickup = false,
    bool? isLoading,
    String? errorMessage,
    Set<String>? dismissedPickupIds,
  }) {
    return PickupDispatchState(
      nearbyPickups: nearbyPickups ?? this.nearbyPickups,
      activePickup: activePickup ?? this.activePickup,
      latestNewPickup: clearLatestNewPickup
          ? null
          : (latestNewPickup ?? this.latestNewPickup),
      isLoading: isLoading ?? this.isLoading,
      errorMessage: errorMessage,
      dismissedPickupIds: dismissedPickupIds ?? this.dismissedPickupIds,
    );
  }
}

class PickupDispatchNotifier extends StateNotifier<PickupDispatchState> {
  final http.Client _client;
  final AudioFeedbackService _audioService;
  final Set<String> _knownPickupIds = <String>{};
  static const String _handledPrefsKey = 'handled_pickup_keys';
  bool _prefsLoaded = false;

  static List<String> get _urlsToTry => AppConfig.candidateUrls;

  PickupDispatchState get currentState => state;

  PickupDispatchNotifier({
    http.Client? client,
    AudioFeedbackService? audioService,
  })  : _client = client ?? http.Client(),
        _audioService = audioService ?? AudioFeedbackService(),
        super(const PickupDispatchState());

  Future<void> _ensureHandledLoaded() async {
    if (_prefsLoaded) return;
    _prefsLoaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getStringList(_handledPrefsKey) ?? const <String>[];
      if (saved.isNotEmpty) {
        _knownPickupIds.addAll(saved);
        state = state.copyWith(
          dismissedPickupIds: {...state.dismissedPickupIds, ...saved},
        );
      }
    } catch (_) {}
  }

  Future<void> _persistHandledKeys(Iterable<String> keys) async {
    final cleaned = keys.where((k) => k.isNotEmpty).toSet();
    if (cleaned.isEmpty) return;
    _knownPickupIds.addAll(cleaned);
    final updated = {...state.dismissedPickupIds, ...cleaned};
    state =
        state.copyWith(dismissedPickupIds: updated, clearLatestNewPickup: true);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_handledPrefsKey, updated.toList());
    } catch (_) {}
  }

  bool _isHandled(PickupRequestDto p) {
    if (state.dismissedPickupIds.contains(p.id)) return true;
    if (p.publicCode.isNotEmpty &&
        state.dismissedPickupIds.contains(p.publicCode)) {
      return true;
    }
    if (state.activePickup?.id == p.id) return true;
    final st = p.status.toUpperCase();
    return st != 'CREATED' && st != 'DISPATCHED';
  }

  /// Polls or fetches incoming citizen pickups from /pickups (with /pickup/nearby fallback)
  Future<List<PickupRequestDto>> fetchNearbyPickups({
    required double lat,
    required double lng,
    double radiusMeters = 25000.0,
    bool playAudioAlert = true,
  }) async {
    await _ensureHandledLoaded();
    state = state.copyWith(isLoading: true, clearLatestNewPickup: true);

    for (final base in _urlsToTry) {
      for (final endpoint in ['pickups', 'pickup/nearby']) {
        try {
          final uri = Uri.parse('$base/$endpoint').replace(queryParameters: {
            'lat': lat.toString(),
            'lng': lng.toString(),
            'radius_meters': radiusMeters.toString(),
          });

          final headers = await SessionService.getAuthHeaders();
          final response = await _client
              .get(uri, headers: headers)
              .timeout(const Duration(seconds: 12));
          if (response.statusCode == 200) {
            final List<dynamic> data = jsonDecode(response.body);
            final items = data
                .map((json) =>
                    PickupRequestDto.fromJson(json as Map<String, dynamic>))
                .where((p) => !_isHandled(p))
                .toList();

            // Sort newest CREATED requests to the top
            items.sort((a, b) => b.createdAt.compareTo(a.createdAt));

            PickupRequestDto? newlyDiscovered;
            for (final item in items) {
              if (!_knownPickupIds.contains(item.id) &&
                  item.status.toUpperCase() == 'CREATED') {
                newlyDiscovered ??= item;
              }
              _knownPickupIds.add(item.id);
            }

            if (newlyDiscovered != null && playAudioAlert) {
              final distStr = (newlyDiscovered.estimatedDistanceKm ?? 1.5)
                  .toStringAsFixed(1);
              final areaStr = newlyDiscovered.addressText ?? '';
              final prompt =
                  'नवीन घरपोच पिकअप विनंती आली आहे — $distStr किमी दूर $areaStr';
              await _audioService.speak(prompt);
            }

            state = state.copyWith(
              nearbyPickups: items,
              latestNewPickup: newlyDiscovered,
              isLoading: false,
            );
            return items;
          }
        } catch (e) {
          debugPrint('[PickupDispatch] Poll failed on $base/$endpoint: $e');
        }
      }
    }

    state = state.copyWith(isLoading: false);
    return state.nearbyPickups;
  }

  /// Collector accepts a pickup request
  Future<bool> acceptPickup(PickupRequestDto pickup) async {
    state = state.copyWith(isLoading: true);
    await _persistHandledKeys([pickup.id, pickup.publicCode]);

    for (final base in _urlsToTry) {
      try {
        final headers = await SessionService.getAuthHeaders();
        final uri = Uri.parse('$base/pickup/${pickup.id}/accept');
        final response = await _client
            .post(uri, headers: headers)
            .timeout(const Duration(seconds: 15));

        if (response.statusCode == 200) {
          final updated = PickupRequestDto.fromJson(jsonDecode(response.body));
          final remaining =
              state.nearbyPickups.where((p) => p.id != pickup.id).toList();

          state = state.copyWith(
            activePickup: updated,
            nearbyPickups: remaining,
            clearLatestNewPickup: true,
            isLoading: false,
          );

          await _audioService
              .speak('पिकअप स्वीकारले आहे. नॅव्हिगेशन सुरू करा.');
          return true;
        }
      } catch (e) {
        debugPrint('[PickupDispatch] Accept failed on $base: $e');
      }
    }

    // Local optimistic acceptance if offline
    final collectorId = await SessionService.getCollectorId() ??
        await SessionService.getOrCreateCollectorId();
    final remaining =
        state.nearbyPickups.where((p) => p.id != pickup.id).toList();
    state = state.copyWith(
      activePickup: PickupRequestDto(
        id: pickup.id,
        publicCode: pickup.publicCode,
        status: 'ACCEPTED',
        categories: pickup.categories,
        photoUrls: pickup.photoUrls,
        addressText: pickup.addressText,
        latitude: pickup.latitude,
        longitude: pickup.longitude,
        estimatedDistanceKm: pickup.estimatedDistanceKm,
        assignedCollectorId: collectorId,
        citizenPhone: pickup.citizenPhone,
        customerName: pickup.customerName,
        weightCategory: pickup.weightCategory,
        notes: pickup.notes,
        preferredTimeSlot: pickup.preferredTimeSlot,
        createdAt: pickup.createdAt,
      ),
      nearbyPickups: remaining,
      isLoading: false,
    );
    await _audioService.speak('पिकअप स्वीकारले आहे.');
    return true;
  }

  /// Collector declines a pickup request and persists dismissal across polls/restarts.
  Future<void> declinePickup(PickupRequestDto pickup) async {
    await _persistHandledKeys([pickup.id, pickup.publicCode]);
    final remaining =
        state.nearbyPickups.where((p) => p.id != pickup.id).toList();
    state = state.copyWith(
      nearbyPickups: remaining,
      clearLatestNewPickup: true,
    );
    for (final base in _urlsToTry) {
      try {
        final headers = await SessionService.getAuthHeaders();
        await _client
            .post(Uri.parse('$base/pickup/${pickup.id}/decline'),
                headers: headers)
            .timeout(const Duration(seconds: 8));
        break;
      } catch (_) {}
    }
  }

  /// Ingests an incoming Supabase Realtime `postgres_changes` record for `pickup_requests`.
  PickupRequestDto? ingestRealtimeRecord(Map<String, dynamic> record) {
    final dto = PickupRequestDto.fromJson(record);
    if (dto.id.isEmpty) return null;

    final statusUpper = dto.status.toUpperCase();
    if (statusUpper == 'CREATED' || statusUpper == 'DISPATCHED') {
      if (_isHandled(dto)) return null;
      final updatedList = [
        dto,
        ...state.nearbyPickups.where((p) => p.id != dto.id),
      ];
      state = state.copyWith(nearbyPickups: updatedList);
      return dto;
    }

    // Update activePickup if it matches
    if (state.activePickup != null && state.activePickup!.id == dto.id) {
      state = state.copyWith(
        activePickup: statusUpper == 'COMPLETED' ? null : dto,
      );
    }
    return null;
  }

  /// Mark arrived at destination
  Future<bool> markArrived(String pickupId) async {
    for (final base in _urlsToTry) {
      try {
        final headers = await SessionService.getAuthHeaders();
        final uri = Uri.parse('$base/pickup/$pickupId/arrived');
        final response = await _client
            .post(uri, headers: headers)
            .timeout(const Duration(seconds: 4));
        if (response.statusCode == 200) {
          debugPrint('[PickupDispatch] Marked arrived for $pickupId');
          break;
        }
      } catch (_) {}
    }

    if (state.activePickup != null && state.activePickup!.id == pickupId) {
      state = state.copyWith(
        activePickup: PickupRequestDto(
          id: state.activePickup!.id,
          publicCode: state.activePickup!.publicCode,
          status: 'ARRIVED',
          categories: state.activePickup!.categories,
          photoUrls: state.activePickup!.photoUrls,
          addressText: state.activePickup!.addressText,
          latitude: state.activePickup!.latitude,
          longitude: state.activePickup!.longitude,
          estimatedDistanceKm: state.activePickup!.estimatedDistanceKm,
          assignedCollectorId: state.activePickup!.assignedCollectorId,
          citizenPhone: state.activePickup!.citizenPhone,
          customerName: state.activePickup!.customerName,
          weightCategory: state.activePickup!.weightCategory,
          notes: state.activePickup!.notes,
          preferredTimeSlot: state.activePickup!.preferredTimeSlot,
          createdAt: state.activePickup!.createdAt,
        ),
      );
    }
    await _audioService.speak('तुम्ही पोहोचला आहात. वजन व माल तपासा.');
    return true;
  }

  /// Complete pickup after offline lot creation
  Future<bool> completePickup(String pickupId, {String? lotId}) async {
    for (final base in _urlsToTry) {
      try {
        final headers = await SessionService.getAuthHeaders();
        final uri = Uri.parse('$base/pickup/$pickupId/complete');
        final response = await _client
            .post(
              uri,
              headers: headers,
              body: jsonEncode({'lot_id': lotId}),
            )
            .timeout(const Duration(seconds: 4));
        if (response.statusCode == 200) {
          break;
        }
      } catch (_) {}
    }

    state = state.copyWith(activePickup: null);
    await _audioService.speak('पिकअप यशस्वीरित्या पूर्ण झाले.');
    return true;
  }

  /// Dismisses alert locally so it won't ring repeatedly
  void dismissAlert(String pickupId) {
    final dismissed = {...state.dismissedPickupIds, pickupId};
    final remaining =
        state.nearbyPickups.where((p) => p.id != pickupId).toList();
    state = state.copyWith(
      nearbyPickups: remaining,
      dismissedPickupIds: dismissed,
    );
  }
}

final pickupDispatchProvider =
    StateNotifierProvider<PickupDispatchNotifier, PickupDispatchState>((ref) {
  final audioService = ref.watch(audioServiceProvider);
  return PickupDispatchNotifier(audioService: audioService);
});
