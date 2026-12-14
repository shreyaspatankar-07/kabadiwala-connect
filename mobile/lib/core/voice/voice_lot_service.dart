import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:record_platform_interface/record_platform_interface.dart';
import 'package:uuid/uuid.dart';

import '../auth/session_service.dart';
import '../config/app_config.dart';
import 'voice_lot_models.dart';

abstract class VoicePermissionGateway {
  Future<VoicePermissionStatus> requestMicrophonePermission();
  Future<bool> openAppSettingsPage();
}

class PermissionHandlerVoiceGateway implements VoicePermissionGateway {
  @override
  Future<VoicePermissionStatus> requestMicrophonePermission() async {
    final status = await Permission.microphone.request();
    if (status.isGranted || status.isLimited) {
      return VoicePermissionStatus.granted;
    }
    if (status.isPermanentlyDenied || status.isRestricted) {
      return VoicePermissionStatus.permanentlyDenied;
    }
    return VoicePermissionStatus.denied;
  }

  @override
  Future<bool> openAppSettingsPage() => openAppSettings();
}

abstract class VoiceAudioRecorder {
  Future<void> startRecording(String outputPath);
  Future<String?> stopRecording();
  Future<void> cancel();
  Future<void> dispose();
}

class RecordVoiceAudioRecorder implements VoiceAudioRecorder {
  final String _recorderId = const Uuid().v4();
  bool _created = false;

  @override
  Future<void> startRecording(String outputPath) async {
    if (!_created) {
      await RecordPlatform.instance.create(_recorderId);
      _created = true;
    }
    await RecordPlatform.instance.start(
      _recorderId,
      const RecordConfig(
        encoder: AudioEncoder.aacLc,
        bitRate: 64000,
        sampleRate: 16000,
        numChannels: 1,
      ),
      path: outputPath,
    );
  }

  @override
  Future<String?> stopRecording() async {
    if (!_created) return null;
    return await RecordPlatform.instance.stop(_recorderId);
  }

  @override
  Future<void> cancel() async {
    if (!_created) return;
    try {
      await RecordPlatform.instance.cancel(_recorderId);
    } catch (_) {}
  }

  @override
  Future<void> dispose() async {
    if (!_created) return;
    try {
      await RecordPlatform.instance.dispose(_recorderId);
      _created = false;
    } catch (_) {}
  }
}

abstract class VoiceLotApiClient {
  Future<VoiceLotParseResult> parseLotAudio({
    required File audioFile,
    String lang = 'auto',
  });

  void cancelActiveRequest();
}

class HttpVoiceLotApiClient implements VoiceLotApiClient {
  HttpVoiceLotApiClient({
    http.Client Function()? clientFactory,
    Future<String?> Function()? tokenProvider,
  })  : _clientFactory = clientFactory ?? http.Client.new,
        _tokenProvider = tokenProvider ?? SessionService.getAuthToken;

  static const Duration requestDeadline = Duration(seconds: 12);

  final http.Client Function() _clientFactory;
  final Future<String?> Function() _tokenProvider;
  http.Client? _activeClient;

  @override
  void cancelActiveRequest() {
    try {
      _activeClient?.close();
    } catch (_) {}
    _activeClient = null;
  }

  @override
  Future<VoiceLotParseResult> parseLotAudio({
    required File audioFile,
    String lang = 'auto',
  }) async {
    cancelActiveRequest();
    final client = _clientFactory();
    _activeClient = client;

    try {
      final uri = Uri.parse('${AppConfig.apiBaseUrl}/voice/parse-lot');
      final request = http.MultipartRequest('POST', uri);
      request.fields['lang'] = lang;

      final token = await _tokenProvider();
      if (token != null && token.isNotEmpty) {
        request.headers['Authorization'] = 'Bearer $token';
      }

      request.files.add(
        await http.MultipartFile.fromPath(
          'audio',
          audioFile.path,
        ),
      );

      final streamed = await client.send(request).timeout(requestDeadline);
      final response = await http.Response.fromStream(streamed).timeout(requestDeadline);

      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body) as Map<String, dynamic>;
        return VoiceLotParseResult.fromJson(decoded);
      }

      String code = 'TRANSCRIPTION_FAILED';
      String message = 'Voice parsing failed (HTTP ${response.statusCode}).';
      try {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) {
          final err = decoded['error'];
          if (err is Map<String, dynamic>) {
            code = (err['code'] ?? code).toString();
            message = (err['message'] ?? message).toString();
          } else if (decoded['detail'] != null) {
            message = decoded['detail'].toString();
          }
        }
      } catch (_) {}

      throw VoiceApiException(
        code: code,
        message: message,
        statusCode: response.statusCode,
      );
    } on VoiceApiException {
      rethrow;
    } on TimeoutException {
      throw const VoiceApiException(
        code: 'TRANSCRIPTION_TIMEOUT',
        message: 'Voice transcription timed out.',
        statusCode: 504,
      );
    } on SocketException {
      throw const VoiceApiException(
        code: 'NETWORK_OFFLINE',
        message: 'No internet connection.',
      );
    } on http.ClientException catch (e) {
      throw VoiceApiException(
        code: 'VOICE_SERVICE_UNAVAILABLE',
        message: e.message,
      );
    } finally {
      if (identical(_activeClient, client)) {
        _activeClient = null;
      }
      try {
        client.close();
      } catch (_) {}
    }
  }
}

bool get _isFlutterTestEnvironment {
  try {
    if (Platform.environment.containsKey('FLUTTER_TEST')) return true;
  } catch (_) {}
  return false;
}

Future<String> createTempVoiceRecordingPath() async {
  Directory dir;
  if (_isFlutterTestEnvironment) {
    dir = Directory.systemTemp;
  } else {
    try {
      dir = await getTemporaryDirectory();
    } catch (_) {
      dir = Directory.systemTemp;
    }
  }
  final ts = DateTime.now().millisecondsSinceEpoch;
  return '${dir.path}${Platform.pathSeparator}kc_voice_$ts.m4a';
}

Future<void> deleteTempVoiceFile(String? path) async {
  if (path == null || path.isEmpty) return;
  try {
    final f = File(path);
    if (f.existsSync()) {
      f.deleteSync();
    }
  } catch (e) {
    debugPrint('[VoiceLotService] Temp file cleanup skipped: $e');
  }
}
