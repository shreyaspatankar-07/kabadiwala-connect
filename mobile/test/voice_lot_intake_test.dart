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

class TrackingAudioService extends AudioFeedbackService {
  TrackingAudioService() : super.custom(enableAudio: false);

  int spokenCount = 0;
  int stopCount = 0;
  String? lastSpoken;

  @override
  Future<void> speakCustomText(String text, {String? localeOverride}) async {
    spokenCount++;
    lastSpoken = text;
  }

  @override
  Future<void> stop() async {
    stopCount++;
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

  testWidgets(
      '1. Permission denial shows localized guidance without blocking manual intake',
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

    await tester
        .pumpWidget(buildSubject(perm: perm, recorder: recorder, api: api));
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

  testWidgets(
      '3. 10s auto-stop triggers exactly one stop and prevents duplicate upload',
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
                    outputPath:
                        '${Directory.systemTemp.path}/auto_stop_test.m4a',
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

  testWidgets(
      '4. Successful autofill updates category, weight, payout, TTS, and Correct never submits lot',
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

    await tester
        .ensureVisible(find.byKey(const Key('btn_voice_confirm_correct')));
    await tester.tap(find.byKey(const Key('btn_voice_confirm_correct')));
    await tester.pumpAndSettle();

    expect(savedCount, 0);
    expect(find.textContaining('पक्के झाले'), findsOneWidget);
  });

  testWidgets(
      '5. Ambiguous response with valid weight fills 10 kg and preserves unresolved category',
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

    await tester
        .pumpWidget(buildSubject(perm: perm, recorder: recorder, api: api));
    await tester.pumpAndSettle();

    await openVoiceSheet(tester);
    await tester.tap(find.byKey(const Key('btn_voice_stop_and_fill')));
    await tester.pumpAndSettle();

    final weightField = tester
        .widget<TextFormField>(find.byKey(const Key('manual_weight_field')));
    expect(weightField.controller?.text, '10');

    // Only the genuinely still-missing field is asked for. Weight is already
    // filled, so the stale backend "CRT vs LCD" prompt is superseded by a plain
    // material-type question and weight is never requested again.
    expect(find.textContaining('CRT की LCD ते निवडा.'), findsNothing);
    expect(find.textContaining('वजन किती आहे'), findsNothing);
    expect(find.textContaining('मालाचा प्रकार सांगा'), findsOneWidget);
  });

  testWidgets(
      '6. Edge AI suggests CRT then Voice says PCB -> PCB wins with no conflict chooser',
      (tester) async {
    final edgeCompleter = Completer<List<PredictionResult>>();
    final classifier = DelayedEdgeClassifier(edgeCompleter);
    final perm = FakePermissionGateway(VoicePermissionStatus.granted);
    final recorder = FakeAudioRecorder();
    final api = FakeVoiceApiClient((_, __) async {
      return const VoiceLotParseResult(
        transcript: 'दहा किलो पीसीबी',
        category: 'PCB',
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
      locale: 'en',
    ));
    await tester.pumpAndSettle();

    // Edge AI resolves first and pre-fills CRT (nothing chosen by user yet).
    await tester.tap(find.byKey(const Key('btn_scan_edge_ai')));
    await tester.pump();
    edgeCompleter.complete(const [
      PredictionResult(
        categoryId: 'CRT',
        displayNameKey: 'catCrt',
        confidence: 0.91,
        icon: Icons.tv_rounded,
        color: Colors.orange,
      ),
    ]);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('category_tile_CRT')), findsOneWidget);

    // Voice says PCB -> applied immediately, strictly overriding Edge AI.
    await openVoiceSheet(tester);
    await tester.tap(find.byKey(const Key('btn_voice_stop_and_fill')));
    await tester.pumpAndSettle();

    // The ML-vs-voice conflict chooser is never rendered, in any form.
    expect(find.byKey(const Key('voice_edge_conflict_box')), findsNothing);
    expect(find.byKey(const Key('btn_conflict_edge_CRT')), findsNothing);
    expect(find.byKey(const Key('btn_conflict_voice_PCB')), findsNothing);
    expect(find.byKey(const Key('voice_confirmation_card')), findsOneWidget);

    // PCB (not CRT) is the category held on the form.
    await tester
        .ensureVisible(find.byKey(const Key('btn_voice_confirm_correct')));
    await tester.tap(find.byKey(const Key('btn_voice_confirm_correct')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Confirmed: PCB, 10 kg'), findsOneWidget);
  });

  testWidgets(
      '7. Voice response arriving after form submission/reset is ignored cleanly',
      (tester) async {
    final perm = FakePermissionGateway(VoicePermissionStatus.granted);
    final recorder = FakeAudioRecorder();
    final apiCompleter = Completer<VoiceLotParseResult>();
    final api = FakeVoiceApiClient((_, __) => apiCompleter.future);

    await tester
        .pumpWidget(buildSubject(perm: perm, recorder: recorder, api: api));
    await tester.pumpAndSettle();

    await openVoiceSheet(tester);
    await tester.tap(find.byKey(const Key('btn_voice_stop_and_fill')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byKey(const Key('voice_inline_processing')), findsOneWidget);

    // Collector submits the lot manually while voice request is still in-flight
    await tester
        .ensureVisible(find.byKey(const Key('save_offline_lot_button')));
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

  testWidgets(
      '8. TTS failure never blocks lot intake & timeout preserves photo + fields',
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
      find.text(
          'सध्या आवाज सेवा उपलब्ध नाही. खाली मालाचा प्रकार आणि वजन निवडा.'),
      findsOneWidget,
    );
    // Captured photo badge still preserved
    expect(find.text('≤ 200 KB ✓ SHA-256'), findsOneWidget);
  });

  testWidgets(
      '9. 401 Unauthorized shows session expired message instead of generic unavailable',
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

    await tester
        .pumpWidget(buildSubject(perm: perm, recorder: recorder, api: api));
    await tester.pumpAndSettle();

    await openVoiceSheet(tester);
    await tester.tap(find.byKey(const Key('btn_voice_stop_and_fill')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('voice_error_banner')), findsOneWidget);
    expect(find.text('Session expired — please log in again'), findsOneWidget);
  });

  testWidgets(
      '10. Turn 1 gives category only, turn 2 gives weight only -> both merge with no clarification loop',
      (tester) async {
    final perm = FakePermissionGateway(VoicePermissionStatus.granted);
    final recorder = FakeAudioRecorder();
    final audio = TrackingAudioService();
    int turn = 0;
    final api = FakeVoiceApiClient((_, __) async {
      turn++;
      if (turn == 1) {
        return const VoiceLotParseResult(
          transcript: 'मिक्स्ड प्लास्टिक',
          category: 'Mixed Plastics',
          weightKg: null,
          confidence: 'medium',
          status: 'partial',
          source: 'deterministic',
          requiresConfirmation: true,
          clarificationPrompt: 'वजन किती आहे — किलोमध्ये सांगा?',
        );
      }
      return const VoiceLotParseResult(
        transcript: 'दोन किलो',
        category: null,
        weightKg: 2.0,
        confidence: 'medium',
        status: 'partial',
        source: 'deterministic',
        requiresConfirmation: true,
        clarificationPrompt: 'मालाचा प्रकार सांगा — उदा. पीसीबी किंवा केबल?',
      );
    });

    await tester.pumpWidget(buildSubject(
      perm: perm,
      recorder: recorder,
      api: api,
      audio: audio,
      locale: 'en',
    ));
    await tester.pumpAndSettle();

    // Turn 1: category only, weight still missing.
    await openVoiceSheet(tester);
    await tester.tap(find.byKey(const Key('btn_voice_stop_and_fill')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('voice_confirmation_card')), findsOneWidget);

    // Turn 2: weight only -> must merge with the category captured in turn 1.
    await tester.ensureVisible(find.byKey(const Key('btn_voice_speak_again')));
    await tester.tap(find.byKey(const Key('btn_voice_speak_again')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(find.byKey(const Key('btn_voice_stop_and_fill')));
    await tester.pumpAndSettle();

    expect(turn, 2);

    // Both fields are held at once, so neither prompt may appear again.
    expect(find.text('Mixed Plastics'), findsOneWidget);
    expect(find.textContaining('2 kg'), findsWidgets);
    // Match the exact clarification questions: a bare `textContaining('weigh')`
    // also matches static helper copy such as "Auto-syncs weight from BLE
    // scale" and would fail for the wrong reason.
    expect(find.textContaining('Which material type'), findsNothing);
    expect(
      find.text('How much does it weigh, in kilograms?'),
      findsNothing,
    );

    // Finalizing shows BOTH merged fields in a single quiet chip.
    await tester
        .ensureVisible(find.byKey(const Key('btn_voice_confirm_correct')));
    await tester.tap(find.byKey(const Key('btn_voice_confirm_correct')));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Confirmed: Mixed Plastics, 2 kg'),
      findsOneWidget,
    );
  });

  testWidgets('11. Correct stops TTS, hides the prompt and never re-asks',
      (tester) async {
    final perm = FakePermissionGateway(VoicePermissionStatus.granted);
    final recorder = FakeAudioRecorder();
    final audio = TrackingAudioService();
    final api = FakeVoiceApiClient((_, __) async {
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
      audio: audio,
      locale: 'en',
    ));
    await tester.pumpAndSettle();

    await openVoiceSheet(tester);
    await tester.tap(find.byKey(const Key('btn_voice_stop_and_fill')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('voice_confirmation_card')), findsOneWidget);
    // TTS fires exactly once per voice response.
    expect(audio.spokenCount, 1);

    // Rebuilds never re-speak.
    await tester.pump(const Duration(seconds: 1));
    expect(audio.spokenCount, 1);

    await tester
        .ensureVisible(find.byKey(const Key('btn_voice_confirm_correct')));
    await tester.tap(find.byKey(const Key('btn_voice_confirm_correct')));
    await tester.pumpAndSettle();

    // TTS is stopped and the interactive card collapses into a quiet chip.
    expect(audio.stopCount, greaterThanOrEqualTo(1));
    expect(find.byKey(const Key('voice_confirmation_card')), findsNothing);
    expect(find.byKey(const Key('voice_confirmed_chip')), findsOneWidget);
    expect(find.byKey(const Key('btn_voice_confirm_correct')), findsNothing);
    expect(find.byKey(const Key('btn_voice_speak_again')), findsNothing);
    // No "is it correct?" re-prompt of any kind.
    expect(audio.spokenCount, 1);
  });

  testWidgets(
      '12. 3-item batch renders MultiItemVoiceCard and Save All writes 3 lots',
      (tester) async {
    final perm = FakePermissionGateway(VoicePermissionStatus.granted);
    final recorder = FakeAudioRecorder();
    final api = FakeVoiceApiClient((_, __) async {
      return const VoiceLotParseResult(
        transcript: 'plastic 2kg, magnet 1kg, crt 5kg',
        category: 'Mixed Plastics',
        weightKg: 2.0,
        confidence: 'high',
        status: 'success',
        source: 'deterministic',
        requiresConfirmation: false,
        items: <ParsedVoiceLotItem>[
          ParsedVoiceLotItem(
              category: 'Mixed Plastics',
              weightKg: 2.0,
              confidence: 'high',
              rawSegment: 'plastic 2kg'),
          ParsedVoiceLotItem(
              category: 'Motors & Magnets',
              weightKg: 1.0,
              confidence: 'high',
              rawSegment: 'magnet 1kg'),
          ParsedVoiceLotItem(
              category: 'CRT',
              weightKg: 5.0,
              confidence: 'high',
              rawSegment: 'crt 5kg'),
        ],
      );
    });

    await tester.pumpWidget(
        buildSubject(perm: perm, recorder: recorder, api: api, locale: 'en'));
    await tester.pumpAndSettle();

    // A captured photo is required before the batch can be saved.
    await tester.tap(find.byKey(const Key('btn_scan_edge_ai')));
    await tester.pumpAndSettle();

    await openVoiceSheet(tester);
    await tester.tap(find.byKey(const Key('btn_voice_stop_and_fill')));
    await tester.pumpAndSettle();

    // Batch card replaces the single-item confirmation card entirely.
    expect(find.byKey(const Key('multi_item_voice_card')), findsOneWidget);
    expect(find.byKey(const Key('voice_confirmation_card')), findsNothing);
    expect(find.text('Batch Voice Intake (3 Items)'), findsOneWidget);
    expect(find.byKey(const Key('multi_item_row_0')), findsOneWidget);
    expect(find.byKey(const Key('multi_item_row_1')), findsOneWidget);
    expect(find.byKey(const Key('multi_item_row_2')), findsOneWidget);

    // Combined weight 2 + 1 + 5 = 8 kg.
    expect(find.text('8 kg'), findsOneWidget);

    // Each row shows its own payout; the summary tile shows their sum.
    int rowPayout(int index) {
      final texts = tester.widgetList<Text>(
        find.descendant(
          of: find.byKey(Key('multi_item_row_$index')),
          matching: find.byType(Text),
        ),
      );
      for (final t in texts) {
        final match = RegExp(r'₹(\d+)').firstMatch(t.data ?? '');
        if (match != null) return int.parse(match.group(1)!);
      }
      return -1;
    }

    final p0 = rowPayout(0);
    final p1 = rowPayout(1);
    final p2 = rowPayout(2);
    expect(p0, greaterThan(0));
    expect(p1, greaterThan(0));
    expect(p2, greaterThan(0));
    expect(find.text('₹${p0 + p1 + p2}'), findsOneWidget);

    // Save All writes one Drift lot per batch item.
    expect(find.byKey(const Key('btn_multi_item_save_all')), findsOneWidget);
    expect(find.text('Save All (3 Lots)'), findsOneWidget);
    await tester
        .ensureVisible(find.byKey(const Key('btn_multi_item_save_all')));
    await tester.tap(find.byKey(const Key('btn_multi_item_save_all')));
    await tester.pumpAndSettle();

    final lots = await lotRepo.getOfflineLots();
    expect(lots.length, 3);
    expect(lots.map((l) => l.category).toSet(),
        {'Mixed_Plastics', 'Motors_Magnets', 'CRT'});
    expect(lots.map((l) => l.weightKg).toSet(), {2.0, 1.0, 5.0});
    // Batch card is cleared after a successful save.
    expect(find.byKey(const Key('multi_item_voice_card')), findsNothing);
  });

  testWidgets(
      '13. Incomplete multi-item response falls back to the single-item card',
      (tester) async {
    final perm = FakePermissionGateway(VoicePermissionStatus.granted);
    final recorder = FakeAudioRecorder();
    final api = FakeVoiceApiClient((_, __) async {
      return const VoiceLotParseResult(
        transcript: 'plastic 2kg, magnet',
        category: 'Mixed Plastics',
        weightKg: 2.0,
        confidence: 'medium',
        status: 'partial',
        source: 'deterministic',
        requiresConfirmation: true,
        // Second item has no usable weight, so the batch is NOT valid.
        items: <ParsedVoiceLotItem>[
          ParsedVoiceLotItem(
              category: 'Mixed Plastics',
              weightKg: 2.0,
              confidence: 'high',
              rawSegment: 'plastic 2kg'),
          ParsedVoiceLotItem(
              category: 'Motors & Magnets',
              weightKg: 0.0,
              confidence: 'low',
              rawSegment: 'magnet'),
        ],
      );
    });

    await tester.pumpWidget(
        buildSubject(perm: perm, recorder: recorder, api: api, locale: 'en'));
    await tester.pumpAndSettle();

    await openVoiceSheet(tester);
    await tester.tap(find.byKey(const Key('btn_voice_stop_and_fill')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('multi_item_voice_card')), findsNothing);
    expect(find.byKey(const Key('voice_confirmation_card')), findsOneWidget);
    expect(find.byKey(const Key('btn_voice_confirm_correct')), findsOneWidget);
  });

  testWidgets(
      '14. Combine as 1 Lot writes one lot with summed weight and itemized notes',
      (tester) async {
    final perm = FakePermissionGateway(VoicePermissionStatus.granted);
    final recorder = FakeAudioRecorder();
    final api = FakeVoiceApiClient((_, __) async {
      return const VoiceLotParseResult(
        transcript: 'plastic 1kg, pcb 2kg, magnet 2kg',
        category: 'Mixed Plastics',
        weightKg: 1.0,
        confidence: 'high',
        status: 'success',
        source: 'deterministic',
        requiresConfirmation: false,
        items: <ParsedVoiceLotItem>[
          ParsedVoiceLotItem(
              category: 'Mixed Plastics',
              weightKg: 1.0,
              confidence: 'high',
              rawSegment: 'plastic 1kg'),
          ParsedVoiceLotItem(
              category: 'PCB',
              weightKg: 2.0,
              confidence: 'high',
              rawSegment: 'pcb 2kg'),
          ParsedVoiceLotItem(
              category: 'Motors & Magnets',
              weightKg: 2.0,
              confidence: 'high',
              rawSegment: 'magnet 2kg'),
        ],
      );
    });

    await tester.pumpWidget(
        buildSubject(perm: perm, recorder: recorder, api: api, locale: 'en'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('btn_scan_edge_ai')));
    await tester.pumpAndSettle();

    await openVoiceSheet(tester);
    await tester.tap(find.byKey(const Key('btn_voice_stop_and_fill')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('multi_item_voice_card')), findsOneWidget);
    expect(
        find.byKey(const Key('btn_multi_item_combine_single')), findsOneWidget);
    expect(find.textContaining('Combine as 1 Lot'), findsOneWidget);

    await tester
        .ensureVisible(find.byKey(const Key('btn_multi_item_combine_single')));
    await tester.tap(find.byKey(const Key('btn_multi_item_combine_single')));
    await tester.pumpAndSettle(const Duration(seconds: 2));

    final lots = await lotRepo.getOfflineLots();
    expect(lots, hasLength(1),
        reason: 'Combine must write ONE consolidated lot, not one per item');
    expect(lots.single.weightKg, 5.0);
    expect(lots.single.category, 'Mixed_Plastics');
    expect(lots.single.notes, contains('Combined batch (3 items)'));
    expect(lots.single.notes, contains('PCB 2.0 kg'));
    expect(lots.single.notes, contains('Motors & Magnets 2.0 kg'));
    expect(lots.single.notes, contains('Mixed Plastics 1.0 kg'));

    // The batch card is cleared after a successful combine+save.
    expect(find.byKey(const Key('multi_item_voice_card')), findsNothing);
  });
}
