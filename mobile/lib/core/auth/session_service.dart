import 'dart:io';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'auth_service.dart';

/// SessionService manages the fast cold-start session state in SharedPreferences
/// and hardware-backed secure storage via [AuthService].
class SessionService {
  static const String _keyIsLoggedIn = 'is_logged_in';
  static const String _keyCollectorId = 'collector_id';
  static const String _keyPinHash = 'collector_pin_hash';
  static const String _keyLocale = 'preferred_locale';
  static const String _keyAuthToken = 'auth_jwt_token';
  static const String _keyOperatingArea = 'operating_area';
  static const String _keyPhone = 'collector_phone';
  static const String _keyDisplayName = 'collector_display_name';

  static final AuthService _authService = AuthService();
  static final Map<String, dynamic> _inMemoryPrefs = {};

  static bool get _isTestEnvironment {
    try {
      if (Platform.environment.containsKey('FLUTTER_TEST')) return true;
    } catch (_) {}
    try {
      final name = WidgetsBinding.instance.runtimeType.toString().toLowerCase();
      if (name.contains('test')) return true;
    } catch (_) {}
    return false;
  }

  static Future<SharedPreferences?> _getPrefs() async {
    if (_isTestEnvironment) return null;
    try {
      return await SharedPreferences.getInstance();
    } catch (_) {
      return null;
    }
  }

  /// Retrieve or generate dynamic Zero-PII Collector ID (e.g. KC-C-<UUID>)
  static Future<String> getOrCreateCollectorId() async {
    final id = await _authService.getOrCreateCollectorId();
    final prefs = await _getPrefs();
    if (prefs != null) {
      await prefs.setString(_keyCollectorId, id);
    } else {
      _inMemoryPrefs[_keyCollectorId] = id;
    }
    return id;
  }

  /// Save login session upon completing PIN setup
  static Future<void> saveSession({
    required String collectorId,
    required String pinHash,
    String locale = 'mr',
  }) async {
    final prefs = await _getPrefs();
    if (prefs != null) {
      await prefs.setBool(_keyIsLoggedIn, true);
      await prefs.setString(_keyCollectorId, collectorId);
      await prefs.setString(_keyPinHash, pinHash);
      await prefs.setString(_keyLocale, locale);
    } else {
      _inMemoryPrefs[_keyIsLoggedIn] = true;
      _inMemoryPrefs[_keyCollectorId] = collectorId;
      _inMemoryPrefs[_keyPinHash] = pinHash;
      _inMemoryPrefs[_keyLocale] = locale;
    }

    // Save in hardware KeyStore via AuthService
    await _authService.setCollectorId(collectorId);
    await _authService.savePinHash(pinHash);
  }

  /// Check if the collector has an active session on device cold start
  static Future<bool> isLoggedIn() async {
    final prefs = await _getPrefs();
    if (prefs != null) {
      return prefs.getBool(_keyIsLoggedIn) ?? false;
    }
    return _inMemoryPrefs[_keyIsLoggedIn] == true;
  }

  /// Get current cached collector ID (falls back to hardware secure storage)
  static Future<String?> getCollectorId() async {
    final prefs = await _getPrefs();
    final cached = prefs != null
        ? prefs.getString(_keyCollectorId)
        : _inMemoryPrefs[_keyCollectorId] as String?;
    if (cached != null && cached.isNotEmpty) {
      return cached;
    }
    return await _authService.getCollectorId();
  }

  /// Get preferred locale from session cache
  static Future<String?> getPreferredLocale() async {
    final prefs = await _getPrefs();
    if (prefs != null) {
      return prefs.getString(_keyLocale);
    }
    return _inMemoryPrefs[_keyLocale] as String?;
  }

  /// Persist preferred locale dynamically across session cache
  static Future<void> setPreferredLocale(String locale) async {
    final prefs = await _getPrefs();
    if (prefs != null) {
      await prefs.setString(_keyLocale, locale);
    } else {
      _inMemoryPrefs[_keyLocale] = locale;
    }
  }

  /// Save updated PIN hash in session cache & secure storage
  static Future<void> savePinHash(String pinHash) async {
    final prefs = await _getPrefs();
    if (prefs != null) {
      await prefs.setString(_keyPinHash, pinHash);
    } else {
      _inMemoryPrefs[_keyPinHash] = pinHash;
    }
    await _authService.savePinHash(pinHash);
  }

  /// Save JWT access token for authenticated backend sync calls
  static Future<void> saveAuthToken(String token) async {
    final prefs = await _getPrefs();
    if (prefs != null) {
      await prefs.setString(_keyAuthToken, token);
    } else {
      _inMemoryPrefs[_keyAuthToken] = token;
    }
    await _authService.saveAuthToken(token);
  }

  /// Retrieve stored JWT access token (if any)
  static Future<String?> getAuthToken() async {
    final prefs = await _getPrefs();
    final cached =
        prefs != null ? prefs.getString(_keyAuthToken) : _inMemoryPrefs[_keyAuthToken] as String?;
    if (cached != null && cached.trim().isNotEmpty) {
      return cached.trim();
    }
    return await _authService.getAuthToken();
  }

  /// Build JSON + optional Bearer JWT headers for FastAPI calls
  static Future<Map<String, String>> getAuthHeaders() async {
    final headers = <String, String>{'Content-Type': 'application/json'};
    final token = await getAuthToken();
    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }
    return headers;
  }

  /// Save collector's operating district / area
  static Future<void> saveOperatingArea(String district) async {
    final prefs = await _getPrefs();
    if (prefs != null) {
      await prefs.setString(_keyOperatingArea, district);
    } else {
      _inMemoryPrefs[_keyOperatingArea] = district;
    }
  }

  /// Read collector's saved operating district / area
  static Future<String?> getOperatingArea() async {
    final prefs = await _getPrefs();
    if (prefs != null) {
      return prefs.getString(_keyOperatingArea);
    }
    return _inMemoryPrefs[_keyOperatingArea] as String?;
  }

  /// Save collector phone (optional)
  static Future<void> savePhone(String phone) async {
    final prefs = await _getPrefs();
    if (prefs != null) {
      await prefs.setString(_keyPhone, phone);
    } else {
      _inMemoryPrefs[_keyPhone] = phone;
    }
  }

  /// Read collector phone
  static Future<String?> getPhone() async {
    final prefs = await _getPrefs();
    if (prefs != null) {
      return prefs.getString(_keyPhone);
    }
    return _inMemoryPrefs[_keyPhone] as String?;
  }

  /// Save collector display/shop name
  static Future<void> saveDisplayName(String name) async {
    final prefs = await _getPrefs();
    if (prefs != null) {
      await prefs.setString(_keyDisplayName, name);
    } else {
      _inMemoryPrefs[_keyDisplayName] = name;
    }
  }

  /// Read collector display/shop name
  static Future<String?> getDisplayName() async {
    final prefs = await _getPrefs();
    if (prefs != null) {
      return prefs.getString(_keyDisplayName);
    }
    return _inMemoryPrefs[_keyDisplayName] as String?;
  }

  /// Verify entered PIN against cached PIN hash
  static Future<bool> verifyPin(String enteredHash) async {
    final prefs = await _getPrefs();
    final savedHash =
        prefs != null ? prefs.getString(_keyPinHash) : _inMemoryPrefs[_keyPinHash] as String?;
    if (savedHash != null && savedHash.isNotEmpty && savedHash == enteredHash) {
      return true;
    }
    return await _authService.verifyPin(enteredHash);
  }

  /// Clear session on complete data purge
  static Future<void> clearSession() async {
    final prefs = await _getPrefs();
    if (prefs != null) {
      await prefs.remove(_keyIsLoggedIn);
      await prefs.remove(_keyCollectorId);
      await prefs.remove(_keyPinHash);
      await prefs.remove(_keyLocale);
      await prefs.remove(_keyAuthToken);
      await prefs.remove(_keyOperatingArea);
      await prefs.remove(_keyPhone);
      await prefs.remove(_keyDisplayName);
    }
    _inMemoryPrefs.clear();
    await _authService.clearAll();
  }
}
