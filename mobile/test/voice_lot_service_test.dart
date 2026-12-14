import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kabadiwala_mobile/core/voice/voice_lot_models.dart';
import 'package:kabadiwala_mobile/core/voice/voice_lot_service.dart';

void main() {
  group('VoiceLotParseResult & Localization', () {
    test('normalizes backend category names to mobile canonical IDs', () {
      final motors = VoiceLotParseResult.fromJson({
        'transcript': '5 kg motor',
        'category': 'Motors & Magnets',
        'weight_kg': 5.0,
        'confidence': 'high',
        'status': 'success',
        'source': 'deterministic',
        'requires_confirmation': true,
      });
      expect(motors.normalizedCategory, 'Motors_Magnets');
      expect(motors.validWeightKg, 5.0);

      final plastics = VoiceLotParseResult.fromJson({
        'transcript': '10 kg plastic',
        'category': 'Mixed Plastics',
        'weight_kg': 10,
        'confidence': 'high',
        'status': 'success',
        'source': 'deterministic',
        'requires_confirmation': true,
      });
      expect(plastics.normalizedCategory, 'Mixed_Plastics');
      expect(plastics.validWeightKg, 10.0);

      final unknown = VoiceLotParseResult.fromJson({
        'transcript': 'unknown',
        'category': 'GoldBars',
        'weight_kg': -5.0,
        'confidence': 'low',
        'status': 'failed',
        'source': 'deterministic',
        'requires_confirmation': true,
      });
      expect(unknown.normalizedCategory, isNull);
      expect(unknown.validWeightKg, isNull);
    });

    test('builds localized TTS confirmation for resolved fields only', () {
      expect(
        VoiceLocalization.buildTtsConfirmation(
          locale: 'mr',
          resolvedCategory: 'PCB',
          resolvedWeightKg: 20.0,
        ),
        'पीसीबी, 20 किलो. माहिती बरोबर आहे का?',
      );
      expect(
        VoiceLocalization.buildTtsConfirmation(
          locale: 'hi',
          resolvedCategory: null,
          resolvedWeightKg: 10.0,
        ),
        '10 किलो। क्या जानकारी सही है?',
      );
      expect(
        VoiceLocalization.buildTtsConfirmation(
          locale: 'en',
          resolvedCategory: 'Cables',
          resolvedWeightKg: 2.5,
        ),
        'Cables, 2.50 kg. Are these details correct?',
      );
    });
  });

  group('HttpVoiceLotApiClient', () {
    late Directory tempDir;
    late File dummyAudio;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('kc_voice_test_');
      dummyAudio = File('${tempDir.path}/sample.m4a');
      await dummyAudio.writeAsBytes([1, 2, 3, 4]);
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('parses 200 JSON response from /voice/parse-lot', () async {
      final mockClient = MockClient((request) async {
        expect(request.url.path, endsWith('/voice/parse-lot'));
        expect(request.headers['Authorization'], 'Bearer test-jwt');
        return http.Response(
          jsonEncode({
            'transcript': 'वीस किलो पीसीबी',
            'category': 'PCB',
            'weight_kg': 20.0,
            'confidence': 'high',
            'status': 'success',
            'source': 'deterministic',
            'requires_confirmation': true,
            'clarification_prompt': null,
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final api = HttpVoiceLotApiClient(
        clientFactory: () => mockClient,
        tokenProvider: () async => 'test-jwt',
      );
      final res = await api.parseLotAudio(audioFile: dummyAudio, lang: 'auto');
      expect(res.transcript, 'वीस किलो पीसीबी');
      expect(res.normalizedCategory, 'PCB');
      expect(res.validWeightKg, 20.0);
    });

    test('maps backend AppError codes to VoiceApiException', () async {
      final mockClient = MockClient((_) async {
        return http.Response(
          jsonEncode({
            'error': {
              'code': 'VOICE_RATE_LIMITED',
              'message': 'Rate limit exceeded',
              'details': null,
            }
          }),
          429,
        );
      });

      final api = HttpVoiceLotApiClient(
        clientFactory: () => mockClient,
        tokenProvider: () async => null,
      );
      await expectLater(
        () => api.parseLotAudio(audioFile: dummyAudio),
        throwsA(
          isA<VoiceApiException>()
              .having((e) => e.code, 'code', 'VOICE_RATE_LIMITED')
              .having((e) => e.statusCode, 'statusCode', 429),
        ),
      );
    });

    test('retries once on 401 when tokenRefresher returns a new token',
        () async {
      int attempts = 0;
      final mockClient = MockClient((request) async {
        attempts++;
        if (attempts == 1) {
          expect(request.headers['Authorization'], 'Bearer stale-jwt');
          return http.Response('{"detail":"expired"}', 401);
        }
        expect(request.headers['Authorization'], 'Bearer fresh-jwt');
        return http.Response(
          jsonEncode({
            'transcript': 'पाच किलो पीसीबी',
            'category': 'PCB',
            'weight_kg': 5.0,
            'confidence': 'high',
            'status': 'success',
            'source': 'deterministic',
            'requires_confirmation': true,
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final api = HttpVoiceLotApiClient(
        clientFactory: () => mockClient,
        tokenProvider: () async => 'stale-jwt',
        tokenRefresher: () async => 'fresh-jwt',
      );
      final res = await api.parseLotAudio(audioFile: dummyAudio);
      expect(attempts, 2);
      expect(res.normalizedCategory, 'PCB');
      expect(res.validWeightKg, 5.0);
    });

    test(
        'throws SESSION_EXPIRED on 401/403 when unauthenticated or refresh fails',
        () async {
      final mockClient = MockClient((_) async {
        return http.Response(
            '{"error":{"code":"AUTH_INVALID_CREDENTIALS"}}', 401);
      });

      final api = HttpVoiceLotApiClient(
        clientFactory: () => mockClient,
        tokenProvider: () async => null,
      );
      await expectLater(
        () => api.parseLotAudio(audioFile: dummyAudio),
        throwsA(
          isA<VoiceApiException>()
              .having((e) => e.code, 'code', 'SESSION_EXPIRED')
              .having((e) => e.message, 'message',
                  'Session expired — please log in again')
              .having((e) => e.statusCode, 'statusCode', 401),
        ),
      );
    });
  });
}
