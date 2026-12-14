import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config/app_config.dart';
import 'session_service.dart';

/// Single source of truth for the backend JWT attached to authenticated calls.
///
/// Endpoints such as `/sync/pull`, `/sync/push`, `/lots` and `/pickups` are
/// declared with `get_optional_current_user` on the FastAPI backend, so they
/// answer `200 OK` even when the request carries no `Authorization` header.
/// `/voice/parse-lot` is declared with `get_current_user`, so it answers
/// `401 Unauthorized` unless a valid JWT is attached — which is exactly what
/// happened in production because the mobile app never stored a token.
///
/// [AuthTokenService] closes that gap and keeps the token in the same place the
/// working sync endpoints read it from (`SessionService.getAuthHeaders()` ->
/// `SessionService.getAuthToken()`):
/// * [provisionWithPin] exchanges phone + PIN for a JWT (`POST /auth/pin/login`).
/// * [provisionWithOtp] exchanges phone + OTP for a JWT (`POST /auth/otp/verify`).
/// * [refreshAccessToken] re-reads the stored token and, when the collector has
///   unlocked with a PIN in this session, silently re-logs in for a fresh one so
///   a `401` can be retried once.
///
/// The PIN is held in memory only (never written to disk) and is dropped on
/// [clearSessionCredentials].
class AuthTokenService {
  AuthTokenService({
    http.Client Function()? clientFactory,
    String baseUrl = AppConfig.apiBaseUrl,
  })  : _clientFactory = clientFactory ?? http.Client.new,
        _hasCustomClient = clientFactory != null,
        _baseUrl = baseUrl;

  static const Duration requestDeadline = Duration(seconds: 10);

  /// Shared instance used by [HttpVoiceLotApiClient] and the login screens.
  static final AuthTokenService instance = AuthTokenService();

  final http.Client Function() _clientFactory;
  final bool _hasCustomClient;
  final String _baseUrl;

  String? _sessionPhone;
  String? _sessionPin;

  static bool get _isTestEnvironment {
    try {
      if (Platform.environment.containsKey('FLUTTER_TEST')) return true;
    } catch (_) {}
    return false;
  }

  /// Token read by every authenticated call (`/sync/*`, `/lots`, voice).
  Future<String?> storedAccessToken() => SessionService.getAuthToken();

  /// Remembers the credentials of the current unlock so a `401` mid-session can
  /// be retried once with a freshly issued token. In-memory only.
  void cacheSessionCredentials({required String phone, required String pin}) {
    _sessionPhone = phone.trim();
    _sessionPin = pin;
  }

  /// Drops the in-memory credentials (logout / data purge).
  void clearSessionCredentials() {
    _sessionPhone = null;
    _sessionPin = null;
  }

  /// Returns a usable token, re-reading secure storage and — when the collector
  /// unlocked with a PIN this session — silently re-logging in for a fresh JWT.
  Future<String?> refreshAccessToken() async {
    final phone = _sessionPhone;
    final pin = _sessionPin;
    if (phone != null && phone.isNotEmpty && pin != null && pin.isNotEmpty) {
      final fresh = await provisionWithPin(phone: phone, pin: pin);
      if (fresh != null && fresh.isNotEmpty) return fresh;
    }
    final stored = await SessionService.getAuthToken();
    if (stored != null && stored.trim().isNotEmpty) return stored.trim();
    return null;
  }

  /// Exchanges phone + 4-digit PIN for a JWT and persists it for all callers.
  Future<String?> provisionWithPin({
    required String phone,
    required String pin,
    bool remember = true,
  }) async {
    final token = await _requestToken('/auth/pin/login', {
      'phone': phone.trim(),
      'pin': pin,
    });
    if (token != null) {
      await SessionService.saveAuthToken(token);
      if (remember) cacheSessionCredentials(phone: phone, pin: pin);
    }
    return token;
  }

  /// Exchanges phone + OTP for a JWT and persists it for all callers.
  Future<String?> provisionWithOtp({
    required String phone,
    required String otp,
    String operatingArea = 'Mumbai Suburban',
  }) async {
    final token = await _requestToken('/auth/otp/verify', {
      'phone': phone.trim(),
      'otp': otp.trim(),
      'operating_area': operatingArea,
    });
    if (token != null) {
      await SessionService.saveAuthToken(token);
    }
    return token;
  }

  Future<String?> _requestToken(String path, Map<String, Object?> body) async {
    // Never fire real network calls from widget/unit tests unless the caller
    // injected an explicit client.
    if (_isTestEnvironment && !_hasCustomClient) return null;

    http.Client? client;
    try {
      client = _clientFactory();
      final response = await client
          .post(
            Uri.parse('$_baseUrl$path'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode(body),
          )
          .timeout(requestDeadline);

      if (response.statusCode != 200) {
        debugPrint('[AuthTokenService] $path -> HTTP ${response.statusCode}');
        return null;
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) return null;
      final token = decoded['access_token']?.toString().trim();
      if (token == null || token.isEmpty) return null;
      return token;
    } on TimeoutException {
      debugPrint('[AuthTokenService] $path timed out');
      return null;
    } catch (e) {
      debugPrint('[AuthTokenService] $path error: $e');
      return null;
    } finally {
      try {
        client?.close();
      } catch (_) {}
    }
  }
}
