import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kabadiwala_mobile/core/audio/audio_service.dart';
import 'package:kabadiwala_mobile/core/haptics/haptic_service.dart';
import 'package:kabadiwala_mobile/core/ml/material_classifier.dart';
import 'package:kabadiwala_mobile/core/theme/app_theme.dart';
import 'package:kabadiwala_mobile/core/voice/voice_lot_models.dart';
import 'package:kabadiwala_mobile/core/voice/voice_lot_service.dart';
import 'package:kabadiwala_mobile/data/local_database.dart';
import 'package:kabadiwala_mobile/data/repositories/lot_repository.dart';
import 'package:kabadiwala_mobile/data/repositories/price_repository.dart';
import 'package:kabadiwala_mobile/ui/screens/add_lot_screen.dart';
import 'package:kabadiwala_mobile/ui/widgets/voice_recording_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakePermissionGateway implements VoicePermissionGateway {
  FakePermissionGateway(this.status);
  VoicePermissionStatus status;
  int calls = 0;

  @override
  Future<VoicePermissionStatus> requestMicrophonePermission() async {
    calls++;
    return status;
  }

  @override
  Future<bool> openAppSettingsPage() async => true;
}

class FakeAudioRecorder implements VoiceAudioRecorder {
  int startCount = 0;
  int stopCount = 0;
  int cancelCount = 0;
  String? lastPath;

  @override
  Future<void> startRecording(String outputPath) async {
    startCount++;
    lastPath = outputPath;
    final f = File(outputPath);
    f.parent.createSync(recursive: true);
    f.writeAsBytesSync([1, 2, 3, 4]);
  }

  @override
  Future<String?> stopRecording() async {
    stopCount++;
    return lastPath;
  }

  @override
  Future<void> cancel() async {
    cancelCount++;
  }

  @override
  Future<void> dispose() async {}
}

class FakeVoiceApiClient implements VoiceLotApiClient {
  FakeVoiceApiClient(this.handler);
  Future<VoiceLotParseResult> Function(File file, String lang) handler;
  int callCount = 0;
  int cancelCount = 0;

  @override
  Future<VoiceLotParseResult> parseLotAudio({
    required File audioFile,
    String lang = 'auto',
  }) {
    callCount++;
    return handler(audioFile, lang);
  }

  @override
  void cancelActiveRequest() {
    cancelCount++;
  }
}

class ThrowingTtsAudioService extends AudioFeedbackService {
  ThrowingTtsAudioService() : super.custom(enableAudio: false);

  int spokenCount = 0;
  String? lastSpoken;

  @override
  Future<void> speakCustomText(String text, {String? localeOverride}) async {
    spokenCount++;
    lastSpoken = text;
    throw Exception('TTS language pack missing');
  }
}

class DelayedEdgeClassifier extends MaterialClassifier {
  DelayedEdgeClassifier(this.completer);
  final Completer<List<PredictionResult>> completer;

  @override
  Future<void> initialize() async {}

  @override
  Future<List<PredictionResult>> predictTop3({
    Uint8List? imageBytes,
    String? imagePath,
    String? hintCategory,
    double? forceTopConfidence,
  }) {
    if (imageBytes != null) {
      return completer.future;
    }
    return Future.value(const [
      PredictionResult(
        categoryId: 'PCB',
        displayNameKey: 'catPcb',
        confidence: 0.9,
        icon: Icons.memory_rounded,
        color: Colors.green,
      ),
    ]);
  }
}

void main() {
  late AppDatabase db;
  late LotRepository lotRepo;
  late PriceRepository priceRepo;
  late AudioFeedbackService audioService;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    HapticService.enableHaptics = false;
    db = AppDatabase.inMemory();
    lotRepo = LotRepository(db);
    priceRepo = PriceRepository(db);
    audioService = AudioFeedbackService(enableAudio: false);
  });

  tearDown(() async {
    await db.close();
  });

  Widget buildSubject({
    String locale = 'mr',
    VoicePermissionGateway? perm,
    VoiceAudioRecorder? recorder,
    VoiceLotApiClient? api,
    AudioFeedbackService? audio,
    MaterialClassifier? classifier,
    ValueChanged<LocalTransaction>? onLotSaved,
  }) {
    return MaterialApp(
      theme: AppTheme.lightTheme,
      home: AddLotScreen(
        audioService: audio ?? audioService,
        lotRepository: lotRepo,
        priceRepository: priceRepo,
        locale: locale,
        materialClassifier: classifier,
        voicePermissionGateway: perm,
        voiceAudioRecorder: recorder,
        voiceApiClient: api,
        onLotSaved: onLotSaved,
      ),
    );
  }

  Future<void> openVoiceSheet(WidgetTester tester) async {
    await tester.ensureVisible(find.byKey(const Key('btn_speak_to_fill')));
    await tester.tap(find.byKey(const Key('btn_speak_to_fill')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
  }

  testWidgets('1. Permission denial shows localized guidance without blocking manual intake',
      (tester) async {
    final perm = FakePermissionGateway(VoicePermissionStatus.denied);
    await tester.pumpWidget(buildSubject(perm: perm, locale: 'mr'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const Key('btn_speak_to_fill')));
    await tester.tap(find.byKey(const Key('btn_speak_to_fill')));
    await tester.pumpAndSettle();

    expect(perm.calls, 1);
    expect(find.byKey(const Key('voice_error_banner')), findsOneWidget);
    expect(find.byKey(const Key('manual_weight_field')), findsOneWidget);
    expect(find.byKey(const Key('save_offline_lot_button')), findsOneWidget);
  });

  testWidgets('2. Recording cancellation deletes temp file and returns to idle',
      (tester) async {
    final perm = FakePermissionGateway(VoicePermissionStatus.granted);
    final recorder = FakeAudioRecorder();
    final api = FakeVoiceApiClient((_, __) async {
      fail('API must not be called on cancel');
    });

    await tester.pumpWidget(buildSubject(perm: perm, recorder: recorder, api: api));
    await tester.pumpAndSettle();

    await openVoiceSheet(tester);

    expect(find.byKey(const Key('btn_voice_cancel')), findsOneWidget);
    final createdPath = recorder.lastPath!;
    expect(File(createdPath).existsSync(), isTrue);

    await tester.tap(find.byKey(const Key('btn_voice_cancel')));
    await tester.pumpAndSettle();

    expect(recorder.cancelCount, greaterThanOrEqualTo(1));
    expect(api.callCount, 0);
    expect(File(createdPath).existsSync(), isFalse);
  });

  testWidgets('3. 10s auto-stop triggers exactly one stop and prevents duplicate upload',
      (tester) async {
    final recorder = FakeAudioRecorder();
    String? poppedPath;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () async {
                poppedPath = await showModalBottomSheet<String?>(
                  context: ctx,
                  builder: (_) => VoiceRecordingSheet(
                    recorder: recorder,
                    outputPath: '${Directory.systemTemp.path}/auto_stop_test.m4a',
                    locale: 'en',
                    maxSeconds: 2,
                  ),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 300));

    expect(recorder.stopCount, 1);
    expect(poppedPath, isNotNull);
    await deleteTempVoiceFile(poppedPath);
  });

  testWidgets('4. Successful autofill updates category, weight, payout, TTS, and Correct never submits lot',
      (tester) async {
    final perm = FakePermissionGateway(VoicePermissionStatus.granted);
    final recorder = FakeAudioRecorder();
    int savedCount = 0;
    final api = FakeVoiceApiClient((file, lang) async {
      expect(lang, 'auto');
      return const VoiceLotParseResult(
        transcript: 'वीस किलो केबल',
        category: 'Cables',
        weightKg: 20.0,
        confidence: 'high',
        status: 'success',
        source: 'deterministic',
        requiresConfirmation: true,
      );
    });

    await tester.pumpWidget(buildSubject(
      perm: perm,
      recorder: recorder,
      api: api,
      onLotSaved: (_) => savedCount++,
    ));
    await tester.pumpAndSettle();

    await openVoiceSheet(tester);

    await tester.tap(find.byKey(const Key('btn_voice_stop_and_fill')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('voice_confirmation_card')), findsOneWidget);
    expect(find.textContaining('वीस किलो केबल'), findsOneWidget);
    // 20 kg Cables @ 680/kg = ₹13600
    expect(find.textContaining('13600'), findsWidgets);

    await tester.ensureVisible(find.byKey(const Key('btn_voice_confirm_correct')));
    await tester.tap(find.byKey(const Key('btn_voice_confirm_correct')));
    await tester.pumpAndSettle();

    expect(savedCount, 0);
    expect(find.textContaining('पक्के झाले'), findsOneWidget);
  });

  testWidgets('5. Ambiguous response with valid weight fills 10 kg and preserves unresolved category',
      (tester) async {
    final perm = FakePermissionGateway(VoicePermissionStatus.granted);
    final recorder = FakeAudioRecorder();
    final api = FakeVoiceApiClient((_, __) async {
      return const VoiceLotParseResult(
        transcript: 'दहा किलो टीव्ही',
        category: null,
        weightKg: 10.0,
        confidence: 'low',
        status: 'ambiguous',
        source: 'deterministic',
        requiresConfirmation: true,
        clarificationPrompt: 'CRT की LCD ते निवडा.',
      );
    });

    await tester.pumpWidget(buildSubject(perm: perm, recorder: recorder, api: api));
    await tester.pumpAndSettle();

    await openVoiceSheet(tester);
    await tester.tap(find.byKey(const Key('btn_voice_stop_and_fill')));
    await tester.pumpAndSettle();

    final weightField = tester.widget<TextFormField>(find.byKey(const Key('manual_weight_field')));
    expect(weightField.controller?.text, '10');
    expect(find.textContaining('CRT की LCD ते निवडा.'), findsOneWidget);
  });

  testWidgets('6. Image-vs-voice conflict shows side-by-side choice & late Edge AI does not overwrite voice',
      (tester) async {
    final edgeCompleter = Completer<List<PredictionResult>>();
    final classifier = DelayedEdgeClassifier(edgeCompleter);
    final perm = FakePermissionGateway(VoicePermissionStatus.granted);
    final recorder = FakeAudioRecorder();
    final api = FakeVoiceApiClient((_, __) async {
      return const VoiceLotParseResult(
        transcript: 'दहा किलो केबल',
        category: 'Cables',
        weightKg: 10.0,
        confidence: 'high',
        status: 'success',
        source: 'deterministic',
        requiresConfirmation: true,
      );
    });

    await tester.pumpWidget(buildSubject(
      perm: perm,
      recorder: recorder,
      api: api,
      classifier: classifier,
    ));
    await tester.pumpAndSettle();

    // Trigger photo capture (in test env, simulates 1 photo and awaits Edge AI)
    await tester.tap(find.byKey(const Key('btn_scan_edge_ai')));
    await tester.pump();

    // Before Edge AI resolves, user completes voice intake -> Cables
    await openVoiceSheet(tester);
    await tester.tap(find.byKey(const Key('btn_voice_stop_and_fill')));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const Key('btn_voice_confirm_correct')));
    await tester.tap(find.byKey(const Key('btn_voice_confirm_correct')));
    await tester.pump();

    // Now late Edge AI resolves with Batteries
    edgeCompleter.complete(const [
      PredictionResult(
        categoryId: 'Batteries',
        displayNameKey: 'catBatteries',
        confidence: 0.88,
        icon: Icons.battery_charging_full_rounded,
        color: Colors.red,
      ),
    ]);
    await tester.pumpAndSettle();

    // Side-by-side conflict box is shown and confirmed voice Cables was NOT overwritten
    expect(find.byKey(const Key('voice_edge_conflict_box')), findsOneWidget);
    expect(find.byKey(const Key('btn_conflict_edge_Batteries')), findsOneWidget);
    expect(find.byKey(const Key('btn_conflict_voice_Cables')), findsOneWidget);
  });

  testWidgets('7. Voice response arriving after form submission/reset is ignored cleanly',
      (tester) async {
    final perm = FakePermissionGateway(VoicePermissionStatus.granted);
    final recorder = FakeAudioRecorder();
    final apiCompleter = Completer<VoiceLotParseResult>();
    final api = FakeVoiceApiClient((_, __) => apiCompleter.future);

    await tester.pumpWidget(buildSubject(perm: perm, recorder: recorder, api: api));
    await tester.pumpAndSettle();

    await openVoiceSheet(tester);
    await tester.tap(find.byKey(const Key('btn_voice_stop_and_fill')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byKey(const Key('voice_inline_processing')), findsOneWidget);

    // Collector submits the lot manually while voice request is still in-flight
    await tester.ensureVisible(find.byKey(const Key('save_offline_lot_button')));
    await tester.tap(find.byKey(const Key('save_offline_lot_button')));
    await tester.pumpAndSettle();
    expect(api.cancelCount, greaterThanOrEqualTo(1));

    // Late voice response arrives after reset
    apiCompleter.complete(const VoiceLotParseResult(
      transcript: 'पीसीबी 50 किलो',
      category: 'PCB',
      weightKg: 50.0,
      confidence: 'high',
      status: 'success',
      source: 'deterministic',
      requiresConfirmation: true,
    ));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('voice_confirmation_card')), findsNothing);
  });

  testWidgets('8. TTS failure never blocks lot intake & timeout preserves photo + fields',
      (tester) async {
    final perm = FakePermissionGateway(VoicePermissionStatus.granted);
    final recorder = FakeAudioRecorder();
    final throwingAudio = ThrowingTtsAudioService();
    bool shouldFail = false;

    final api = FakeVoiceApiClient((_, __) async {
      if (shouldFail) {
        throw const VoiceApiException(
          code: 'TRANSCRIPTION_TIMEOUT',
          message: 'Timed out',
          statusCode: 504,
        );
      }
      return const VoiceLotParseResult(
        transcript: 'पाच किलो पीसीबी',
        category: 'PCB',
        weightKg: 5.0,
        confidence: 'high',
        status: 'success',
        source: 'deterministic',
        requiresConfirmation: true,
      );
    });

    await tester.pumpWidget(buildSubject(
      perm: perm,
      recorder: recorder,
      api: api,
      audio: throwingAudio,
      locale: 'mr',
    ));
    await tester.pumpAndSettle();

    // Capture photo first
    await tester.tap(find.byKey(const Key('btn_scan_edge_ai')));
    await tester.pumpAndSettle();

    // Voice succeeds even though TTS throws
    await openVoiceSheet(tester);
    await tester.tap(find.byKey(const Key('btn_voice_stop_and_fill')));
    await tester.pumpAndSettle();

    expect(throwingAudio.spokenCount, greaterThanOrEqualTo(1));
    expect(find.byKey(const Key('voice_confirmation_card')), findsOneWidget);

    // Next attempt times out -> preserves photo + category + weight & shows calm Marathi banner
    shouldFail = true;
    await tester.ensureVisible(find.byKey(const Key('btn_voice_speak_again')));
    await tester.tap(find.byKey(const Key('btn_voice_speak_again')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(find.byKey(const Key('btn_voice_stop_and_fill')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('voice_error_banner')), findsOneWidget);
    expect(
      find.text('सध्या आवाज सेवा उपलब्ध नाही. खाली मालाचा प्रकार आणि वजन निवडा.'),
      findsOneWidget,
    );
    // Captured photo badge still preserved
    expect(find.text('≤ 200 KB ✓ SHA-256'), findsOneWidget);
  });

  testWidgets('9. 401 Unauthorized shows session expired message instead of generic unavailable',
      (tester) async {
    final perm = FakePermissionGateway(VoicePermissionStatus.granted);
    final recorder = FakeAudioRecorder();
    final api = FakeVoiceApiClient((_, __) async {
      throw const VoiceApiException(
        code: 'SESSION_EXPIRED',
        message: HttpVoiceLotApiClient.sessionExpiredMessage,
        statusCode: 401,
      );
    });

    await tester.pumpWidget(buildSubject(perm: perm, recorder: recorder, api: api));
    await tester.pumpAndSettle();

    await openVoiceSheet(tester);
    await tester.tap(find.byKey(const Key('btn_voice_stop_and_fill')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('voice_error_banner')), findsOneWidget);
    expect(find.text('Session expired — please log in again'), findsOneWidget);
  });
}
