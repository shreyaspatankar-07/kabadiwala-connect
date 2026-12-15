import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../../core/audio/audio_service.dart';
import '../../core/auth/session_service.dart';
import '../../core/hardware/image_processor.dart';
import '../../core/services/location_service.dart';
import '../../core/hardware/scale_service.dart';
import '../../core/haptics/haptic_service.dart';
import '../../core/ml/material_classifier.dart';
import '../../core/models/bundled_pickup_selection.dart';
import '../../core/theme/app_theme.dart';
import '../../core/voice/voice_lot_models.dart';
import '../../core/voice/voice_lot_service.dart';
import '../../data/local_database.dart';
import '../../data/matching/offline_matching_engine.dart';
import '../../data/models/lot_item_draft.dart';
import '../../data/repositories/lot_repository.dart';
import '../../data/repositories/price_repository.dart';
import '../../data/safety_repository.dart';
import '../widgets/big_keypad.dart';
import '../widgets/big_tile.dart';
import '../widgets/camera_capture_card.dart';
import '../widgets/condition_chips.dart';
import '../widgets/multi_item_voice_card.dart';
import '../widgets/reference_weight_helper.dart';
import '../widgets/speaker_button.dart';
import '../widgets/value_estimate_card.dart';
import '../widgets/voice_confirmation_card.dart';
import '../widgets/voice_recording_sheet.dart';
import 'best_buyers_screen.dart';
import 'safety_card_detail_screen.dart';

class AddLotScreen extends StatefulWidget {
  const AddLotScreen({
    super.key,
    required this.audioService,
    required this.lotRepository,
    required this.priceRepository,
    this.locale = 'mr',
    this.collectorId,
    this.materialClassifier,
    this.locationService,
    this.scaleService,
    this.onLotSaved,
    this.initialCategory,
    this.initialPublicCode,
    this.initialPhotoUrl,
    this.initialPhotoUrls,
    this.initialLatitude,
    this.initialLongitude,
    this.initialAddress,
    this.initialWeightKg,
    this.showAppBar = true,
    this.voicePermissionGateway,
    this.voiceAudioRecorder,
    this.voiceApiClient,
    this.bundledPickups,
  });

  final AudioFeedbackService audioService;
  final LotRepository lotRepository;
  final PriceRepository priceRepository;
  final String locale;
  final String? collectorId;
  final MaterialClassifier? materialClassifier;
  final LocationService? locationService;
  final BluetoothScaleService? scaleService;
  final ValueChanged<LocalTransaction>? onLotSaved;
  final String? initialCategory;
  final String? initialPublicCode;
  final String? initialPhotoUrl;
  final List<String>? initialPhotoUrls;
  final double? initialLatitude;
  final double? initialLongitude;
  final String? initialAddress;
  final double? initialWeightKg;
  final bool showAppBar;
  final VoicePermissionGateway? voicePermissionGateway;
  final VoiceAudioRecorder? voiceAudioRecorder;
  final VoiceLotApiClient? voiceApiClient;
  final BundledPickupSelection? bundledPickups;

  @override
  State<AddLotScreen> createState() => _AddLotScreenState();
}

class _AddLotScreenState extends State<AddLotScreen> {
  late MaterialClassifier _classifier;
  late LocationService _locationService;
  late BluetoothScaleService _scaleService;
  late TextEditingController _manualWeightController;
  StreamSubscription<double>? _scaleWeightSubscription;
  StreamSubscription<ScaleConnectionStatus>? _scaleStatusSubscription;
  StreamSubscription<List<CachedPrice>>? _priceSubscription;
  ScaleConnectionStatus _scaleStatus = ScaleConnectionStatus.disconnected;
  String _activeCollectorId = 'KC-C-COLLECTOR';

  // Active Draft Items
  final List<LotItemDraft> _draftItems = [];
  final List<ProcessedPhoto> _currentPhotos = [];

  // Active Item Entry State
  String _selectedCategory = 'PCB';
  String? _selectedSubCategory = 'संगणक (Computer)';
  ItemCondition _selectedCondition = ItemCondition.broken;
  String _weightInputString = '5';
  String _weightUnit = 'kg'; // 'kg' or 'gram'
  bool _showAllCategories = false;
  List<PredictionResult> _predictedCategories = [];
  bool _isScaleConnected = false;

  // Location State
  CollectorLocation? _currentLocation;

  // Cached benchmark rates per category
  final Map<String, ({double unitPrice, double minPrice, double maxPrice})>
      _rates = {
    'PCB': (unitPrice: 420.0, minPrice: 390.0, maxPrice: 450.0),
    'Cables': (unitPrice: 680.0, minPrice: 650.0, maxPrice: 720.0),
    'Batteries': (unitPrice: 140.0, minPrice: 120.0, maxPrice: 160.0),
    'LCD': (unitPrice: 45.0, minPrice: 35.0, maxPrice: 55.0),
    'Motors_Magnets': (unitPrice: 85.0, minPrice: 75.0, maxPrice: 95.0),
    'CRT': (unitPrice: 18.0, minPrice: 15.0, maxPrice: 22.0),
    'Mixed_Plastics': (unitPrice: 12.0, minPrice: 10.0, maxPrice: 15.0),
  };

  bool _isRefreshingLocation = false;
  bool _isSavingLot = false;

  // Hybrid Voice-First Intake & Revision Guards
  late VoicePermissionGateway _voicePermissionGateway;
  late VoiceAudioRecorder _voiceAudioRecorder;
  late VoiceLotApiClient _voiceApiClient;
  int _categoryRevision = 0;
  int _weightRevision = 0;
  int _voiceRequestGeneration = 0;
  int _edgeAiRequestGeneration = 0;
  VoiceIntakePhase _voicePhase = VoiceIntakePhase.idle;
  VoiceLotParseResult? _voiceResult;
  bool _voiceConfirmed = false;
  // Batch (multi-item) voice intake. Non-empty only when the last response
  // parsed into >= 2 complete items; otherwise the single-item flow runs.
  List<ParsedVoiceLotItem> _batchVoiceItems = const [];
  bool _isSavingBatch = false;
  // Voice strictly overrides Edge AI: once Voice or a manual tap has chosen a
  // category, Edge AI may no longer pre-fill, overwrite or re-flag it.
  bool _categoryChosenByUser = false;
  // The form seeds a placeholder weight (e.g. "5"), so a positive weight alone
  // does not prove the user captured one. Only an explicit entry counts.
  bool _weightChosenByUser = false;
  // Merged clarification state for the current voice response.
  String? _voiceClarificationPrompt;
  bool _voiceFieldsComplete = false;
  // TTS is spoken at most once per distinct voice response.
  int _voiceResponseSeq = 0;
  int _lastSpokenVoiceResponseId = 0;
  String? _voiceBannerMessage;
  bool _voiceBannerPermanentDenial = false;

  @override
  void initState() {
    super.initState();
    if (widget.collectorId != null && widget.collectorId!.isNotEmpty) {
      _activeCollectorId = widget.collectorId!;
    } else {
      _initCollectorId();
    }

    if (widget.initialCategory != null && widget.initialCategory!.isNotEmpty) {
      _selectedCategory = widget.initialCategory!;
    }
    if (widget.initialWeightKg != null && widget.initialWeightKg! > 0) {
      _weightInputString = widget.initialWeightKg!.toStringAsFixed(
          widget.initialWeightKg!.truncateToDouble() == widget.initialWeightKg!
              ? 0
              : 1);
    }

    // Bundled pickups pre-fill the weight and (when uniform) the category, and
    // both count as user choices so Edge AI can never overwrite them.
    final bundled = widget.bundledPickups;
    if (bundled != null && bundled.isNotEmpty) {
      if (bundled.totalWeightKg > 0) {
        _weightInputString = bundled.totalWeightKg.toStringAsFixed(1);
        _weightChosenByUser = true;
      }
      if (bundled.uniformCategory != null &&
          bundled.uniformCategory!.isNotEmpty) {
        _selectedCategory = bundled.uniformCategory!;
        _categoryChosenByUser = true;
        _categoryRevision++;
      }
    }
    if (widget.initialLatitude != null &&
        widget.initialLongitude != null &&
        (widget.initialLatitude!.abs() >= 0.001 ||
            widget.initialLongitude!.abs() >= 0.001)) {
      _currentLocation = CollectorLocation(
        district: widget.initialAddress ?? 'Pickup Location',
        locality: widget.initialAddress,
        latitude: widget.initialLatitude!,
        longitude: widget.initialLongitude!,
        isFallback: false,
        source: 'pickup',
      );
    }
    final seedUrls = <String>[
      ...(widget.bundledPickups?.combinedPhotoPaths ?? const <String>[]),
      ...(widget.initialPhotoUrls ?? const <String>[]),
      if (widget.initialPhotoUrl != null &&
          widget.initialPhotoUrl!.isNotEmpty &&
          !(widget.initialPhotoUrls ?? const <String>[])
              .contains(widget.initialPhotoUrl))
        widget.initialPhotoUrl!,
    ].take(4).toList();
    for (int i = 0; i < seedUrls.length; i++) {
      final url = seedUrls[i];
      final hash = sha256.convert(utf8.encode(url)).toString();
      _currentPhotos.add(
        ProcessedPhoto(
          id: 'PICKUP_PHOTO_${i + 1}',
          localFilePath: url,
          sha256Hash: hash,
          bytes: Uint8List(0),
          sizeBytes: 0,
          capturedAt: DateTime.now(),
          latitude: widget.initialLatitude,
          longitude: widget.initialLongitude,
          locationString: widget.initialAddress,
        ),
      );
    }
    _classifier = widget.materialClassifier ?? MaterialClassifier();
    _locationService = widget.locationService ?? const LocationService();
    _scaleService = widget.scaleService ??
        (_isTestEnvironment ? StubBluetoothScaleService() : BleScaleService());
    _voicePermissionGateway =
        widget.voicePermissionGateway ?? PermissionHandlerVoiceGateway();
    _voiceAudioRecorder =
        widget.voiceAudioRecorder ?? RecordVoiceAudioRecorder();
    _voiceApiClient = widget.voiceApiClient ?? HttpVoiceLotApiClient();
    _manualWeightController = TextEditingController(text: _weightInputString);

    _scaleStatus = _scaleService.currentStatus;
    _isScaleConnected = (_scaleStatus == ScaleConnectionStatus.connected);

    _scaleStatusSubscription = _scaleService.statusStream.listen((status) {
      if (mounted) {
        setState(() {
          _scaleStatus = status;
          _isScaleConnected = (status == ScaleConnectionStatus.connected);
        });
      }
    });

    _scaleWeightSubscription = _scaleService.weightStream.listen((weight) {
      if (mounted) {
        setState(() {
          _weightInputString = weight
              .toStringAsFixed(weight.truncateToDouble() == weight ? 0 : 2);
          _manualWeightController.text = _weightInputString;
        });
      }
    });

    _initAsyncServices();
  }

  Future<void> _initCollectorId() async {
    final id = await SessionService.getOrCreateCollectorId();
    if (mounted) {
      setState(() {
        _activeCollectorId = id;
      });
    }
  }

  @override
  void dispose() {
    _invalidatePendingVoiceRequests();
    if (widget.voiceAudioRecorder == null) {
      unawaited(_voiceAudioRecorder.dispose());
    }
    _scaleWeightSubscription?.cancel();
    _scaleStatusSubscription?.cancel();
    _priceSubscription?.cancel();
    _manualWeightController.dispose();
    if (widget.scaleService == null) {
      _scaleService.dispose();
    }
    super.dispose();
  }

  Future<void> _initAsyncServices() async {
    await _classifier.initialize();
    _predictedCategories =
        await _classifier.predictTop3(hintCategory: _selectedCategory);

    if (_currentLocation == null) {
      final loc = await _locationService.getCurrentOrFallbackLocation();
      if (mounted) {
        setState(() {
          _currentLocation = loc;
        });
      }
    }

    try {
      final prices = await widget.priceRepository.db
          .select(widget.priceRepository.db.cachedPrices)
          .get();
      if (prices.isNotEmpty && mounted) {
        _applyCachedPrices(prices);
      }
      if (!_isTestEnvironment) {
        _priceSubscription =
            widget.priceRepository.watchAllPrices().listen((livePrices) {
          if (mounted && livePrices.isNotEmpty) {
            _applyCachedPrices(livePrices);
          }
        });
      }
    } catch (_) {}
  }

  void _applyCachedPrices(List<CachedPrice> prices) {
    setState(() {
      for (final p in prices) {
        final cat = PriceRepository.normalizeCategory(p.category);
        _rates[cat] = (
          unitPrice: p.buyingPrice,
          minPrice: p.marketMin,
          maxPrice: p.marketMax,
        );
      }
    });
  }

  Future<void> _refreshLocation() async {
    setState(() {
      _isRefreshingLocation = true;
    });
    await HapticService.selectionClick();
    final loc = await _locationService.getCurrentOrFallbackLocation();
    if (mounted) {
      setState(() {
        _currentLocation = loc;
        _isRefreshingLocation = false;
      });
      final msg = widget.locale == 'hi'
          ? 'स्थान अपडेट हुआ: ${loc.district} (${loc.latitude.toStringAsFixed(4)}, ${loc.longitude.toStringAsFixed(4)})'
          : (widget.locale == 'en'
              ? 'GPS Location Updated: ${loc.district} (${loc.latitude.toStringAsFixed(4)}, ${loc.longitude.toStringAsFixed(4)})'
              : 'GPS स्थान अपडेट झाले: ${loc.district} (${loc.latitude.toStringAsFixed(4)}, ${loc.longitude.toStringAsFixed(4)})');
      unawaited(widget.audioService.speakCustomText(msg));
    }
  }

  double get _currentWeightKg {
    final parsed = double.tryParse(_weightInputString) ?? 0.0;
    return _weightUnit == 'gram' ? (parsed / 1000.0) : parsed;
  }

  double get _currentEstimatedValue {
    final rate = _rates[_selectedCategory] ??
        (unitPrice: 100.0, minPrice: 90.0, maxPrice: 110.0);
    return (_currentWeightKg * rate.unitPrice).roundToDouble();
  }

  double get _currentMinPrice {
    final rate = _rates[_selectedCategory] ??
        (unitPrice: 100.0, minPrice: 90.0, maxPrice: 110.0);
    return (_currentWeightKg * rate.minPrice).roundToDouble();
  }

  double get _currentMaxPrice {
    final rate = _rates[_selectedCategory] ??
        (unitPrice: 100.0, minPrice: 90.0, maxPrice: 110.0);
    return (_currentWeightKg * rate.maxPrice).roundToDouble();
  }

  bool get _isTestEnvironment {
    return WidgetsBinding.instance.runtimeType
        .toString()
        .contains('TestWidgetsFlutterBinding');
  }

  // ---------------------------------------------------------------------------
  // Camera & Multi-Image Gallery Capture (TC-A02 / TC-A06)
  // ---------------------------------------------------------------------------
  Future<ImageSource?> _pickImageSourceSheet() async {
    final isMr = widget.locale == 'mr';
    final isHi = widget.locale == 'hi';
    final remainingSlots = 4 - _currentPhotos.length;
    return showModalBottomSheet<ImageSource>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                isMr
                    ? 'फोटो स्रोत निवडा ($remainingSlots जागा शिल्लक)'
                    : (isHi
                        ? 'फ़ोटो स्रोत चुनें ($remainingSlots शेष)'
                        : 'Select Photo Source ($remainingSlots remaining)'),
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 14),
              SizedBox(
                height: 56,
                child: ElevatedButton.icon(
                  key: const Key('btn_pick_camera'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.greenGoEarn,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () => Navigator.pop(ctx, ImageSource.camera),
                  icon: const Icon(Icons.camera_alt_rounded, size: 26),
                  label: Text(
                    isMr
                        ? 'कॅमेऱ्याने फोटो काढा (Camera)'
                        : (isHi
                            ? 'कैमरे से फ़ोटो लें (Camera)'
                            : 'Capture with Camera'),
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 56,
                child: OutlinedButton.icon(
                  key: const Key('btn_pick_gallery'),
                  onPressed: () => Navigator.pop(ctx, ImageSource.gallery),
                  icon: const Icon(Icons.photo_library_rounded,
                      size: 26, color: AppTheme.greenGoEarn),
                  label: Text(
                    isMr
                        ? 'गॅलरीतून एकापेक्षा जास्त फोटो निवडा (Gallery)'
                        : (isHi
                            ? 'गैलरी से एक या अधिक फ़ोटो चुनें (Gallery)'
                            : 'Choose Multiple from Gallery'),
                    style: const TextStyle(
                        fontSize: 15, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _handleCapturePhoto() async {
    if (_currentPhotos.length >= 4) return;

    ImageSource? selectedSource;
    if (!_isTestEnvironment) {
      selectedSource = await _pickImageSourceSheet();
      if (selectedSource == null) return;
    }

    final String locationStr = await LocationService.getCurrentLocationString();
    final coords = LocationService.parseCoordinates(locationStr);
    final double? currentLat = coords?.latitude ?? _currentLocation?.latitude;
    final double? currentLng = coords?.longitude ?? _currentLocation?.longitude;

    if (coords != null && _currentLocation != null) {
      _currentLocation = CollectorLocation(
        district: _currentLocation!.district,
        locality: _currentLocation!.locality,
        latitude: coords.latitude,
        longitude: coords.longitude,
        isFallback: false,
        source: 'gps',
      );
    }

    final newlyProcessed = <ProcessedPhoto>[];
    if (_isTestEnvironment) {
      newlyProcessed.add(
        ImageProcessor.createMockPhoto(
          photoId:
              'IMG_TEST_${DateTime.now().millisecondsSinceEpoch}_${_currentPhotos.length + 1}',
          latitude: currentLat,
          longitude: currentLng,
          locationString: locationStr,
        ),
      );
    } else {
      try {
        final picker = ImagePicker();
        final remainingSlots = 4 - _currentPhotos.length;
        final List<XFile> pickedFiles;

        if (selectedSource == ImageSource.gallery) {
          final multi = await picker.pickMultiImage(
            maxWidth: 1024,
            maxHeight: 1024,
            imageQuality: 80,
            limit: remainingSlots > 1 ? remainingSlots : null,
          );
          pickedFiles = multi.take(remainingSlots).toList();
        } else {
          final single = await picker.pickImage(
            source: ImageSource.camera,
            maxWidth: 1024,
            maxHeight: 1024,
            imageQuality: 80,
          );
          pickedFiles = single != null ? [single] : const [];
        }

        if (pickedFiles.isEmpty) {
          return;
        }

        for (int i = 0; i < pickedFiles.length; i++) {
          final rawBytes = await pickedFiles[i].readAsBytes();
          final processed = await ImageProcessor.processImage(
            rawBytes: rawBytes,
            photoId:
                'IMG_${DateTime.now().millisecondsSinceEpoch}_${_currentPhotos.length + i + 1}',
            latitude: currentLat,
            longitude: currentLng,
            locationString: locationStr,
          );
          newlyProcessed.add(processed);
        }
      } catch (e) {
        debugPrint('[AddLotScreen] Camera/Gallery capture error: $e');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                widget.locale == 'hi'
                    ? 'फोटो लेने में त्रुटि हुई। कृपया पुनः प्रयास करें।'
                    : (widget.locale == 'en'
                        ? 'Error capturing photo. Please try again.'
                        : 'फोटो काढण्यात त्रुटी आली. कृपया पुन्हा प्रयत्न करा.'),
              ),
              backgroundColor: Colors.red,
            ),
          );
        }
        return;
      }
    }

    if (newlyProcessed.isEmpty) return;

    setState(() {
      _currentPhotos.addAll(newlyProcessed);
    });

    unawaited(widget.audioService
        .speakPrompt('photoCaptured', localeOverride: widget.locale));

    final catRevAtStart = _categoryRevision;
    final edgeGen = ++_edgeAiRequestGeneration;
    final top3 = await _classifier.predictTop3(
      imageBytes: newlyProcessed.first.bytes,
    );

    if (mounted && top3.isNotEmpty && edgeGen == _edgeAiRequestGeneration) {
      final predictedTop = top3.first;
      setState(() {
        _predictedCategories = top3;
        // Edge AI only pre-fills when neither Voice nor a manual tap has chosen
        // a category. It never overwrites or re-flags a user-chosen category.
        if (!_categoryChosenByUser &&
            catRevAtStart == _categoryRevision &&
            !_voiceConfirmed) {
          _selectedCategory = predictedTop.categoryId;
          _updateSubcategoryForCategory(_selectedCategory);
        }
      });
    }
  }

  void _handleRemovePhoto(int index) {
    setState(() {
      _currentPhotos.removeAt(index);
    });
  }

  void _updateSubcategoryForCategory(String category) {
    switch (category) {
      case 'PCB':
        _selectedSubCategory =
            widget.locale == 'hi' ? 'कंप्यूटर बोर्ड' : 'संगणक बोर्ड (Computer)';
        break;
      case 'Batteries':
        _selectedSubCategory = 'Li-ion (लिथियम)';
        break;
      case 'Cables':
        _selectedSubCategory =
            widget.locale == 'hi' ? 'तांबा तार' : 'जाड तांबे (Thick Copper)';
        break;
      default:
        _selectedSubCategory = null;
    }
  }

  void _onDigitPressed(String digit) {
    setState(() {
      if (digit == '.') {
        if (!_weightInputString.contains('.')) {
          _weightInputString += '.';
        }
      } else if (_weightInputString == '0') {
        _weightInputString = digit;
      } else if (_weightInputString.length < 7) {
        _weightInputString += digit;
      }
      _weightRevision++;
      _voiceConfirmed = false;
      _weightChosenByUser = true;
      _manualWeightController.text = _weightInputString;
    });
  }

  void _onBackspacePressed() {
    setState(() {
      if (_weightInputString.length > 1) {
        _weightInputString =
            _weightInputString.substring(0, _weightInputString.length - 1);
      } else {
        _weightInputString = '0';
      }
      _weightRevision++;
      _voiceConfirmed = false;
      _manualWeightController.text = _weightInputString;
    });
  }

  void _addItemToLot() {
    final rate = _rates[_selectedCategory] ??
        (unitPrice: 100.0, minPrice: 90.0, maxPrice: 110.0);
    final newItem = LotItemDraft(
      id: 'ITEM_${DateTime.now().millisecondsSinceEpoch}',
      category: _selectedCategory,
      subCategory: _selectedSubCategory,
      condition: _selectedCondition,
      weightKg: _currentWeightKg,
      weightUnit: _weightUnit,
      unitPrice: rate.unitPrice,
      minPricePerKg: rate.minPrice,
      maxPricePerKg: rate.maxPrice,
      photos: List.from(_currentPhotos),
    );

    setState(() {
      _draftItems.add(newItem);
      _currentPhotos.clear();
      _weightInputString = '0';
      _manualWeightController.text = '0';
    });

    HapticService.heavyImpact();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          widget.locale == 'hi'
              ? 'सामान लॉट में जोड़ा गया (${_draftItems.length} सामान)'
              : 'लॉटमध्ये माल जोडला गेला (${_draftItems.length} वस्तू)',
        ),
        backgroundColor: AppTheme.greenGoEarn,
      ),
    );
  }

  Future<void> _saveOfflineLot() async {
    if (_isSavingLot) return;
    setState(() {
      _isSavingLot = true;
    });

    try {
      if (_currentWeightKg > 0 && _draftItems.isEmpty) {
        _addItemToLot();
      }

      final totalWeight =
          _draftItems.fold(0.0, (acc, item) => acc + item.weightKg);
      final totalQuotedPrice =
          _draftItems.fold(0.0, (acc, item) => acc + item.estimatedTotalValue);
      final primaryCategory = _draftItems.isNotEmpty
          ? _draftItems.first.category
          : _selectedCategory;
      final effectiveCondition = _draftItems.isNotEmpty
          ? _draftItems.first.condition.dbValue
          : _selectedCondition.dbValue;

      final nudgeCard = SafetyRepository().getContextualNudge(
        category: primaryCategory,
        condition: effectiveCondition,
        locale: widget.locale,
      );

      if (nudgeCard != null && !nudgeCard.isAcknowledged) {
        final isDanger = nudgeCard.hazardLevel == 'danger';
        final proceed = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            key: Key('contextual_safety_dialog_${nudgeCard.topicId}'),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: Row(
              children: [
                Icon(
                  isDanger
                      ? Icons.dangerous_rounded
                      : Icons.warning_amber_rounded,
                  color:
                      isDanger ? AppTheme.dangerRed : const Color(0xFFD97706),
                  size: 28,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    nudgeCard.title,
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w900),
                  ),
                ),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(nudgeCard.summary,
                    style: const TextStyle(
                        fontSize: 14, fontWeight: FontWeight.w600)),
                const SizedBox(height: 10),
                ...nudgeCard.instructions.take(2).map(
                      (inst) => Padding(
                        padding: const EdgeInsets.only(bottom: 4.0),
                        child: Text('• $inst',
                            style: const TextStyle(fontSize: 12)),
                      ),
                    ),
              ],
            ),
            actions: [
              TextButton(
                key: const Key('btn_view_full_safety_guide'),
                onPressed: () {
                  Navigator.pop(ctx, false);
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => SafetyCardDetailScreen(
                        card: nudgeCard,
                        locale: widget.locale,
                      ),
                    ),
                  );
                },
                child: Text(widget.locale == 'hi'
                    ? 'पूरा नियम पढ़ें'
                    : (widget.locale == 'en'
                        ? 'Read Full'
                        : 'पूर्ण नियम वाचा')),
              ),
              ElevatedButton(
                key: const Key('btn_acknowledge_nudge_proceed'),
                style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.greenGoEarn),
                onPressed: () {
                  SafetyRepository().acknowledgeCard(nudgeCard.topicId);
                  Navigator.pop(ctx, true);
                },
                child: Text(widget.locale == 'hi'
                    ? 'समझ गया, आगे बढ़ें'
                    : (widget.locale == 'en'
                        ? 'Understood'
                        : 'समजले, पुढे चला')),
              ),
            ],
          ),
        );

        if (proceed != true) {
          return;
        }
      }

      final allPhotoHashes = <String>[];
      for (final item in _draftItems) {
        allPhotoHashes.addAll(item.photoHashes);
      }

      final lat = _currentLocation?.latitude ?? 19.6967;
      final lng = _currentLocation?.longitude ?? 72.7699;

      final effectiveCollectorId = widget.collectorId ??
          (_activeCollectorId != 'KC-C-COLLECTOR'
              ? _activeCollectorId
              : await SessionService.getOrCreateCollectorId());

      final createdLot = await widget.lotRepository.createLotOffline(
        collectorId: effectiveCollectorId,
        category: primaryCategory,
        weightKg: totalWeight > 0 ? totalWeight : _currentWeightKg,
        quotedPrice:
            totalQuotedPrice > 0 ? totalQuotedPrice : _currentEstimatedValue,
        latitude: lat,
        longitude: lng,
        photoHashes: allPhotoHashes,
        items: _draftItems,
        subCategory: _selectedSubCategory,
        condition: _selectedCondition.dbValue,
        notes: (widget.bundledPickups?.combinedManifestNote.isNotEmpty ?? false)
            ? widget.bundledPickups!.combinedManifestNote
            : null,
      );

      widget.onLotSaved?.call(createdLot);

      // Bundled pickups leave the "In Possession" list so they can never be
      // double-bundled into a second recycler lot.
      final bundled = widget.bundledPickups;
      if (bundled != null && bundled.isNotEmpty) {
        try {
          await (widget.lotRepository.db.update(
            widget.lotRepository.db.collectedPickups,
          )..where((p) => p.id.isIn(bundled.pickupIds)))
              .write(
            CollectedPickupsCompanion(
              status: const Value('dispatched'),
              linkedLotId: Value(createdLot.lotId),
            ),
          );
        } catch (e) {
          // Never fail lot intake because a pickup row could not be updated.
          // ignore: avoid_print
          print('[AddLotScreen] Bundled pickup status update failed: $e');
        }
      }

      await HapticService.heavyImpact();
      unawaited(widget.audioService
          .speakPrompt('lotSavedSuccess', localeOverride: widget.locale));

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const Icon(Icons.schedule_rounded,
                    color: Colors.white, size: 24),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    widget.locale == 'hi'
                        ? 'लॉट ${createdLot.lotId} फोन में सहेजा गया (सिंक प्रतीक्षा)'
                        : 'लॉट ${createdLot.lotId} फोनमध्ये सुरक्षित जतन (सिंक बाकी)',
                  ),
                ),
              ],
            ),
            backgroundColor: AppTheme.greenGoEarn,
            duration: const Duration(seconds: 4),
          ),
        );

        _invalidatePendingVoiceRequests();
        setState(() {
          _draftItems.clear();
          _voiceResult = null;
          _voiceConfirmed = false;
          _voiceBannerMessage = null;
          _voiceClarificationPrompt = null;
          _voiceFieldsComplete = false;
          _categoryChosenByUser = false;
          _weightChosenByUser = false;
          _voicePhase = VoiceIntakePhase.idle;
          _currentPhotos.clear();
          _weightInputString = '0';
        });

        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => BestBuyersScreen(
              lot: OfflineLotInput(
                lotId: createdLot.lotId,
                category: createdLot.category,
                weightKg: createdLot.weightKg,
                collectionLat: createdLot.collectionLat,
                collectionLng: createdLot.collectionLng,
              ),
              audioService: widget.audioService,
              db: widget.lotRepository.db,
              locale: widget.locale,
            ),
          ),
        );
      }
    } catch (e, st) {
      // ignore: avoid_print
      print('[AddLotScreen] Error saving offline lot: $e\n$st');
    } finally {
      if (mounted) {
        setState(() {
          _isSavingLot = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final locale = widget.locale;

    final bodyContent = SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            CameraCaptureCard(
              photos: _currentPhotos,
              onCapturePhoto: _handleCapturePhoto,
              onRemovePhoto: _handleRemovePhoto,
              locale: locale,
            ),
            const SizedBox(height: 12),
            _buildDualIntakeButtons(locale),
            _buildBundledPickupBadge(locale),
            _buildBundledManifestCard(locale),
            _buildVoiceStatusArea(locale),
            const SizedBox(height: 14),
            _buildGeotagSection(locale),
            const SizedBox(height: 18),
            _buildCategorySelectionSection(locale),
            const SizedBox(height: 18),
            _buildSubCategoryAndConditionSection(locale),
            const SizedBox(height: 18),
            _buildWeightEntrySection(locale),
            const SizedBox(height: 18),
            ValueEstimateCard(
              estimatedPrice: _currentEstimatedValue,
              minPrice: _currentMinPrice,
              maxPrice: _currentMaxPrice,
              weightKg: _currentWeightKg,
              audioService: widget.audioService,
              locale: locale,
            ),
            const SizedBox(height: 20),
            _buildActionButtons(locale),
            const SizedBox(height: 20),
          ],
        ),
      ),
    );

    if (!widget.showAppBar) {
      return Container(color: AppTheme.backgroundLight, child: bodyContent);
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(
          locale == 'hi'
              ? 'नया माल जोड़ें'
              : (locale == 'en' ? 'Add E-Waste Lot' : 'नवीन माल जोडा'),
          style: const TextStyle(fontWeight: FontWeight.w900),
        ),
        actions: [
          SpeakerButton(
            promptKey: 'tabAddLot',
            audioService: widget.audioService,
            tooltip: 'सूचना ऐका',
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: bodyContent,
    );
  }

  Widget _buildGeotagSection(String locale) {
    final isMr = locale == 'mr';
    final isHi = locale == 'hi';
    final isResolved = _currentLocation != null &&
        _currentLocation!.source != 'pending' &&
        (_currentLocation!.latitude != 0.0 ||
            _currentLocation!.longitude != 0.0);
    final latStr = isResolved
        ? '${_currentLocation!.latitude.toStringAsFixed(4)}° N'
        : null;
    final lngStr = isResolved
        ? '${_currentLocation!.longitude.toStringAsFixed(4)}° E'
        : null;
    final district =
        isResolved ? _currentLocation!.displayPlace : 'Detecting GPS...';
    final isGpsLive = _currentLocation?.source == 'gps';

    return Container(
      key: const Key('geotag_location_card'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF0FDF4),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFF86EFAC), width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: const BoxDecoration(
                  color: AppTheme.greenGoEarn,
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.location_on_rounded,
                    color: Colors.white, size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        Text(
                          isMr
                              ? 'स्वयंचलित GPS स्थान टॅग'
                              : (isHi ? 'ऑटो GPS जियोटैग' : 'Auto GPS Geotag'),
                          style: const TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 15,
                              color: Color(0xFF14532D)),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: isGpsLive
                                ? const Color(0xFFDCFCE7)
                                : const Color(0xFFFEF3C7),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: isGpsLive
                                  ? AppTheme.greenGoEarn
                                  : const Color(0xFFD97706),
                            ),
                          ),
                          child: Text(
                            isGpsLive
                                ? (isMr
                                    ? 'थेट GPS'
                                    : (isHi ? 'लाइव GPS' : 'GPS Live'))
                                : (isMr
                                    ? 'सेव्ह केलेले'
                                    : (isHi ? 'सहेजा गया' : 'Cached')),
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w900,
                              color: isGpsLive
                                  ? const Color(0xFF166534)
                                  : const Color(0xFF92400E),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      latStr != null && lngStr != null
                          ? '$latStr, $lngStr • $district'
                          : district,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        color: Color(0xFF15803D),
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                key: const Key('btn_refresh_gps'),
                icon: _isRefreshingLocation
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: AppTheme.greenGoEarn),
                      )
                    : const Icon(Icons.my_location_rounded,
                        color: AppTheme.greenGoEarn),
                tooltip: isMr
                    ? 'स्थान रिफ्रेश करा'
                    : (isHi ? 'स्थान रिफ्रेश करें' : 'Refresh GPS'),
                onPressed: _isRefreshingLocation ? null : _refreshLocation,
              ),
            ],
          ),
          if (kDebugMode) ...[
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: LocationService.districtCoordinates.keys.map((d) {
                  final isSelected = district == d;
                  return Padding(
                    padding: const EdgeInsets.only(right: 6.0),
                    child: ChoiceChip(
                      label: Text(d,
                          style: TextStyle(
                              fontSize: 12,
                              fontWeight: isSelected
                                  ? FontWeight.w900
                                  : FontWeight.w600)),
                      selected: isSelected,
                      selectedColor: AppTheme.greenGoEarnLight,
                      onSelected: (val) {
                        if (val) {
                          setState(() {
                            _currentLocation =
                                _locationService.selectManualDistrict(d);
                          });
                        }
                      },
                    ),
                  );
                }).toList(),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCategorySelectionSection(String locale) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppTheme.borderColor, width: 2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  locale == 'hi'
                      ? 'AI सुझाई गई श्रेणियां (Top 3):'
                      : (locale == 'en'
                          ? 'AI Suggested Categories:'
                          : 'कॅमेरा सुचवलेले प्रकार (Top 3):'),
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w800),
                ),
              ),
              TextButton(
                onPressed: () {
                  HapticService.selectionClick();
                  setState(() {
                    _showAllCategories = !_showAllCategories;
                  });
                },
                child: Text(
                  _showAllCategories
                      ? (locale == 'hi' ? 'कम दिखाएं' : 'कमी दाखवा')
                      : (locale == 'hi' ? 'सभी देखें' : 'सर्व पहा'),
                  style: const TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 14),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Column(
            children: _predictedCategories.map((pred) {
              final isSelected = _selectedCategory == pred.categoryId;
              return Padding(
                padding: const EdgeInsets.only(bottom: 10.0),
                child: BigTile(
                  key: Key('category_tile_${pred.categoryId}'),
                  title: pred.categoryId,
                  subtitle: locale == 'hi'
                      ? '${pred.confidencePercent}% विश्वसनीयता'
                      : (locale == 'en'
                          ? '${pred.confidencePercent}% Confidence'
                          : '${pred.confidencePercent}% खात्री'),
                  icon: pred.icon,
                  isSelected: isSelected,
                  primaryColor: pred.color,
                  minHeight: 80,
                  onTap: () {
                    setState(() {
                      _categoryRevision++;
                      _voiceConfirmed = false;
                      _categoryChosenByUser = true;
                      _selectedCategory = pred.categoryId;
                      _updateSubcategoryForCategory(_selectedCategory);
                      _refreshClarificationStateAfterManualEdit();
                    });
                  },
                ),
              );
            }).toList(),
          ),
          if (_showAllCategories) ...[
            const Divider(height: 24),
            Text(
              locale == 'hi' ? 'अन्य सभी श्रेणियां:' : 'इतर सर्व प्रकार:',
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: MaterialClassifier.categories.map((cat) {
                final id = cat['id'] as String;
                final isSelected = _selectedCategory == id;
                return ChoiceChip(
                  key: Key('category_tile_$id'),
                  label: Text(id,
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  selected: isSelected,
                  onSelected: (val) {
                    if (val) {
                      setState(() {
                        _categoryRevision++;
                        _voiceConfirmed = false;
                        _categoryChosenByUser = true;
                        _selectedCategory = id;
                        _updateSubcategoryForCategory(id);
                        _refreshClarificationStateAfterManualEdit();
                      });
                    }
                  },
                );
              }).toList(),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSubCategoryAndConditionSection(String locale) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppTheme.borderColor, width: 2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ConditionChips(
            selectedCondition: _selectedCondition,
            onConditionChanged: (cond) {
              setState(() {
                _selectedCondition = cond;
              });
            },
            locale: locale,
          ),
          const SizedBox(height: 16),
          Text(
            locale == 'hi'
                ? 'उप-प्रकार (Sub-category):'
                : 'उप-प्रकार (Sub-category):',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: _getSubcategoriesForActiveCategory(locale).map((sub) {
              final isSelected = _selectedSubCategory == sub;
              return ChoiceChip(
                label: Text(sub,
                    style: const TextStyle(fontWeight: FontWeight.w800)),
                selected: isSelected,
                selectedColor: AppTheme.greenGoEarnLight,
                onSelected: (val) {
                  setState(() {
                    _selectedSubCategory = val ? sub : null;
                  });
                },
              );
            }).toList(),
          ),
          _buildContextualSafetyBanner(locale),
        ],
      ),
    );
  }

  Widget _buildContextualSafetyBanner(String locale) {
    final nudge = SafetyRepository().getContextualNudge(
      category: _selectedCategory,
      condition: _selectedCondition.dbValue,
      locale: locale,
    );

    if (nudge == null) return const SizedBox.shrink();

    String bannerKey = 'contextual_warning_banner';
    if (_selectedCondition == ItemCondition.burnt) {
      bannerKey = 'contextual_burnt_warning_banner';
    } else if (_selectedCategory.toLowerCase().contains('crt')) {
      bannerKey = 'contextual_crt_warning_banner';
    } else if (_selectedCategory.toLowerCase().contains('batter')) {
      bannerKey = 'contextual_battery_warning_banner';
    }

    final isDanger = nudge.hazardLevel == 'danger';

    return Container(
      key: Key(bannerKey),
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDanger ? AppTheme.dangerRedLight : AppTheme.yellowPendingLight,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDanger ? AppTheme.dangerRed : const Color(0xFFD97706),
          width: 1.5,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            isDanger ? Icons.dangerous_rounded : Icons.warning_amber_rounded,
            color: isDanger ? AppTheme.dangerRed : const Color(0xFFD97706),
            size: 26,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  nudge.title,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w900,
                    color:
                        isDanger ? AppTheme.dangerRed : const Color(0xFFB45309),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  nudge.summary,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textHighContrast,
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            key: Key('btn_read_safety_${nudge.topicId}'),
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => SafetyCardDetailScreen(
                    card: nudge,
                    locale: locale,
                  ),
                ),
              );
            },
            child: Text(
              locale == 'hi'
                  ? 'नियम पढ़ें'
                  : (locale == 'en' ? 'Read' : 'नियम वाचा'),
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: isDanger ? AppTheme.dangerRed : const Color(0xFFB45309),
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<String> _getSubcategoriesForActiveCategory(String locale) {
    final isMr = locale == 'mr';
    final isHi = locale == 'hi';

    switch (_selectedCategory) {
      case 'PCB':
        return [
          isMr
              ? 'संगणक (Computer)'
              : (isHi ? 'कंप्यूटर' : 'Computer Motherboard'),
          isMr ? 'मोबाईल (Mobile)' : (isHi ? 'मोबाइल' : 'Mobile Phone PCB'),
          isMr
              ? 'टीव्ही बोर्ड (TV)'
              : (isHi ? 'टीवी बोर्ड' : 'TV & Power Supply PCB'),
        ];
      case 'Batteries':
        return [
          isMr
              ? 'Li-ion (लिथियम)'
              : (isHi ? 'Li-ion (लिथियम)' : 'Lithium-Ion (Li-ion)'),
          isMr
              ? 'Lead-Acid (लेड-अ‍ॅसिड)'
              : (isHi ? 'Lead-Acid (लेड-एसिड)' : 'Lead-Acid (Inverter)'),
        ];
      case 'Cables':
        return [
          isMr
              ? 'जाड तांबे (Thick Copper)'
              : (isHi ? 'तांबा तार' : 'Thick Heavy Copper Wire'),
          isMr
              ? 'मिक्स वायर (Mixed Wire)'
              : (isHi ? 'मिक्स वायर' : 'Mixed Insulated Wire'),
        ];
      default:
        return [
          isMr
              ? 'सामान्य (Standard)'
              : (isHi ? 'साधारण' : 'Standard Mixed Lot'),
        ];
    }
  }

  Widget _buildWeightEntrySection(String locale) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppTheme.borderColor, width: 2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                locale == 'hi' ? 'वजन दर्ज करें:' : 'वजन टाका:',
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
              ),
              Row(
                children: [
                  ChoiceChip(
                    label: const Text('kg',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                    selected: _weightUnit == 'kg',
                    onSelected: (val) {
                      if (val) setState(() => _weightUnit = 'kg');
                    },
                  ),
                  const SizedBox(width: 6),
                  ChoiceChip(
                    label: const Text('gram',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                    selected: _weightUnit == 'gram',
                    onSelected: (val) {
                      if (val) setState(() => _weightUnit = 'gram');
                    },
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(vertical: 14),
            decoration: BoxDecoration(
              color: AppTheme.backgroundLight,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppTheme.borderColor, width: 2),
            ),
            child: Text(
              '$_weightInputString $_weightUnit',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 34,
                fontWeight: FontWeight.w900,
                color: AppTheme.textHighContrast,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: _isScaleConnected
                  ? AppTheme.greenGoEarn.withValues(alpha: 0.08)
                  : AppTheme.backgroundLight,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: _isScaleConnected
                    ? AppTheme.greenGoEarn
                    : AppTheme.borderColor,
                width: 1.5,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  _isScaleConnected
                      ? Icons.bluetooth_connected_rounded
                      : Icons.bluetooth_searching_rounded,
                  color: AppTheme.greenGoEarn,
                  size: 26,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _isScaleConnected
                            ? (locale == 'en'
                                ? 'Scale Connected (${_scaleService.connectedDeviceName ?? "BLE"})'
                                : (locale == 'hi'
                                    ? 'तराजू कनेक्टेड (${_scaleService.connectedDeviceName ?? "BLE"})'
                                    : 'काटा जोडला (${_scaleService.connectedDeviceName ?? "BLE"})'))
                            : (_scaleStatus == ScaleConnectionStatus.scanning
                                ? (locale == 'en'
                                    ? 'Searching for scale...'
                                    : (locale == 'hi'
                                        ? 'तराजू खोज रहे हैं...'
                                        : 'काटा शोधत आहे...'))
                                : (_scaleStatus ==
                                        ScaleConnectionStatus.connecting
                                    ? (locale == 'en'
                                        ? 'Connecting to scale...'
                                        : (locale == 'hi'
                                            ? 'कनेक्ट हो रहा है...'
                                            : 'जोडत आहे...'))
                                    : (locale == 'en'
                                        ? 'Connect Bluetooth Scale'
                                        : (locale == 'hi'
                                            ? 'ब्लूटूथ तराजू कनेक्ट करें'
                                            : 'ब्लूटूथ काटा जोडा')))),
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                          color: _isScaleConnected
                              ? AppTheme.greenGoEarn
                              : AppTheme.textHighContrast,
                        ),
                      ),
                      Text(
                        _isScaleConnected
                            ? (locale == 'en'
                                ? 'Live weight streaming via GATT UART (0xFFE0)'
                                : (locale == 'hi'
                                    ? 'सीधा डिजिटल वजन दर्ज हो रहा है'
                                    : 'थेट डिजिटल वजन नोंदवले जात आहे'))
                            : (locale == 'en'
                                ? 'Auto-syncs weight from BLE scale'
                                : (locale == 'hi'
                                    ? 'कांटे से वजन अपने आप आ जाएगा'
                                    : 'काट्यावरून वजन आपोआप येईल')),
                        style: const TextStyle(
                            fontSize: 11, color: AppTheme.textMuted),
                      ),
                    ],
                  ),
                ),
                if (_scaleStatus == ScaleConnectionStatus.scanning ||
                    _scaleStatus == ScaleConnectionStatus.connecting)
                  const SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(strokeWidth: 2.5),
                  )
                else
                  ElevatedButton(
                    key: const Key('connect_scale_button'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _isScaleConnected
                          ? AppTheme.dangerRed.withValues(alpha: 0.12)
                          : AppTheme.greenGoEarn,
                      foregroundColor:
                          _isScaleConnected ? AppTheme.dangerRed : Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10)),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 8),
                    ),
                    onPressed: () async {
                      await HapticService.selectionClick();
                      if (_isScaleConnected) {
                        await _scaleService.disconnect();
                      } else {
                        await _scaleService.startScan();
                      }
                    },
                    child: Text(
                      _isScaleConnected
                          ? (locale == 'en'
                              ? 'Disconnect'
                              : (locale == 'hi' ? 'हटाएं' : 'तोडा'))
                          : (locale == 'en'
                              ? 'Connect'
                              : (locale == 'hi' ? 'जोड़ें' : 'जोडा')),
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 13),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          TextFormField(
            key: const Key('manual_weight_field'),
            controller: _manualWeightController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            decoration: InputDecoration(
              labelText: locale == 'en'
                  ? 'Manual Weight Entry (Fallback)'
                  : (locale == 'hi'
                      ? 'हाथ से वजन दर्ज करें (वैकल्पिक)'
                      : 'हाताने वजन टाका (पर्याय)'),
              helperText: locale == 'en'
                  ? 'Type weight manually if scale is offline or during testing'
                  : (locale == 'hi'
                      ? 'यदि तराजू बंद या अनुपलब्ध है तो यहाँ वजन टाइप करें'
                      : 'काटा बंद असल्यास किंवा चाचणीसाठी येथे वजन टाइप करा'),
              prefixIcon: const Icon(Icons.edit_note_rounded,
                  color: AppTheme.greenGoEarn),
              suffixText: _weightUnit,
              suffixStyle:
                  const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              border:
                  OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              filled: true,
              fillColor: AppTheme.backgroundLight,
            ),
            onChanged: (val) {
              setState(() {
                _weightRevision++;
                _voiceConfirmed = false;
                _weightChosenByUser = true;
                _weightInputString = val.trim().isEmpty ? '0' : val.trim();
              });
            },
          ),
          const SizedBox(height: 14),
          ReferenceWeightHelper(
            category: _selectedCategory,
            onWeightSelected: (w) {
              setState(() {
                _weightRevision++;
                _voiceConfirmed = false;
                _weightChosenByUser = true;
                _weightUnit = 'kg';
                _weightInputString =
                    w.toStringAsFixed(w.truncateToDouble() == w ? 0 : 1);
                _manualWeightController.text = _weightInputString;
              });
            },
            locale: locale,
          ),
          const SizedBox(height: 14),
          BigKeypad(
            onDigitPressed: _onDigitPressed,
            onBackspacePressed: _onBackspacePressed,
            onSubmitPressed: () {
              HapticService.mediumImpact();
            },
            showSubmit: false,
          ),
        ],
      ),
    );
  }

  Widget _buildActionButtons(String locale) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 58,
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              side: const BorderSide(color: Color(0xFF0284C7), width: 2),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)),
            ),
            onPressed: _addItemToLot,
            icon: const Icon(Icons.add_circle_outline_rounded,
                color: Color(0xFF0284C7), size: 28),
            label: Text(
              locale == 'hi'
                  ? 'इस लॉट में और माल जोड़ें (+)'
                  : (locale == 'en'
                      ? 'Add More Items to Lot (+)'
                      : 'या लॉटमध्ये अजून माल जोडा (+)'),
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: Color(0xFF0284C7),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          key: const Key('btn_save_lot'),
          height: 64,
          child: ElevatedButton.icon(
            key: const Key('save_offline_lot_button'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.greenGoEarn,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)),
            ),
            onPressed: () {
              _saveOfflineLot();
            },
            icon: const Icon(Icons.save_rounded, size: 30),
            label: Text(
              _draftItems.isEmpty
                  ? (locale == 'hi'
                      ? 'माल सुरक्षित सहेजें (Save Offline)'
                      : (locale == 'en'
                          ? 'Save Lot Offline'
                          : 'माल सुरक्षित जतन करा'))
                  : (locale == 'hi'
                      ? 'लॉट पूर्ण करें (${_draftItems.length} सामान)'
                      : (locale == 'en'
                          ? 'Complete Lot (${_draftItems.length} Items)'
                          : 'लॉट पूर्ण करा (${_draftItems.length} वस्तू)')),
              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900),
            ),
          ),
        ),
      ],
    );
  }

  void _invalidatePendingVoiceRequests() {
    _voiceRequestGeneration++;
    _voiceApiClient.cancelActiveRequest();
    if (_voicePhase == VoiceIntakePhase.processing) {
      _voicePhase = VoiceIntakePhase.idle;
    }
  }

  Future<void> _handleVoiceIntakeTap() async {
    if (_voicePhase == VoiceIntakePhase.requestingPermission ||
        _voicePhase == VoiceIntakePhase.recording) {
      return;
    }

    await HapticService.selectionClick();
    // Stop any active TTS before recording
    try {
      await widget.audioService.stop();
    } catch (_) {}

    setState(() {
      _voicePhase = VoiceIntakePhase.requestingPermission;
      _voiceBannerMessage = null;
      _voiceBannerPermanentDenial = false;
    });

    final perm = await _voicePermissionGateway.requestMicrophonePermission();
    if (!mounted) return;

    if (perm != VoicePermissionStatus.granted) {
      final isPermanent = perm == VoicePermissionStatus.permanentlyDenied;
      setState(() {
        _voicePhase = VoiceIntakePhase.error;
        _voiceBannerPermanentDenial = isPermanent;
        _voiceBannerMessage = VoiceLocalization.permissionDeniedText(
          widget.locale,
          permanent: isPermanent,
        );
      });
      return;
    }

    final outputPath = await createTempVoiceRecordingPath();
    if (!mounted) {
      await deleteTempVoiceFile(outputPath);
      return;
    }

    setState(() {
      _voicePhase = VoiceIntakePhase.recording;
    });

    final recordedPath = await showModalBottomSheet<String?>(
      context: context,
      isDismissible: false,
      enableDrag: false,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => VoiceRecordingSheet(
        recorder: _voiceAudioRecorder,
        outputPath: outputPath,
        locale: widget.locale,
      ),
    );

    if (!mounted) {
      await deleteTempVoiceFile(recordedPath ?? outputPath);
      return;
    }

    if (recordedPath == null || recordedPath.isEmpty) {
      await deleteTempVoiceFile(outputPath);
      setState(() {
        _voicePhase = VoiceIntakePhase.idle;
      });
      return;
    }

    await _uploadAndParseVoiceFile(recordedPath);
  }

  Future<void> _uploadAndParseVoiceFile(String filePath) async {
    final generation = ++_voiceRequestGeneration;
    final weightRevAtStart = _weightRevision;

    setState(() {
      _voicePhase = VoiceIntakePhase.processing;
      _voiceBannerMessage = null;
      _voiceBannerPermanentDenial = false;
    });

    try {
      final result = await _voiceApiClient
          .parseLotAudio(
            audioFile: File(filePath),
            lang: 'auto',
          )
          .timeout(HttpVoiceLotApiClient.requestDeadline);

      if (!mounted || generation != _voiceRequestGeneration) {
        return;
      }

      _applyVoiceResult(
        result: result,
        weightRevAtStart: weightRevAtStart,
      );
    } on VoiceApiException catch (e) {
      if (!mounted || generation != _voiceRequestGeneration) {
        return;
      }
      final isAuthError = e.code == 'SESSION_EXPIRED' ||
          e.statusCode == 401 ||
          e.statusCode == 403;
      setState(() {
        _voicePhase = VoiceIntakePhase.error;
        _voiceBannerPermanentDenial = false;
        _voiceBannerMessage = isAuthError
            ? HttpVoiceLotApiClient.sessionExpiredMessage
            : VoiceLocalization.unavailableBannerText(widget.locale);
      });
    } catch (_) {
      if (!mounted || generation != _voiceRequestGeneration) {
        return;
      }
      setState(() {
        _voicePhase = VoiceIntakePhase.error;
        _voiceBannerPermanentDenial = false;
        _voiceBannerMessage =
            VoiceLocalization.unavailableBannerText(widget.locale);
      });
    } finally {
      await deleteTempVoiceFile(filePath);
    }
  }

  void _applyVoiceResult({
    required VoiceLotParseResult result,
    required int weightRevAtStart,
  }) {
    // --- Batch (multi-item) voice intake ---------------------------------
    // A valid batch renders MultiItemVoiceCard and bypasses the single-item
    // confirmation flow entirely. Anything else falls through unchanged.
    if (result.isValidMultiItemBatch) {
      final responseId = ++_voiceResponseSeq;
      setState(() {
        _voicePhase = VoiceIntakePhase.result;
        _voiceResult = null;
        _voiceConfirmed = false;
        _voiceBannerMessage = null;
        _voiceClarificationPrompt = null;
        _voiceFieldsComplete = false;
        _batchVoiceItems = List<ParsedVoiceLotItem>.of(result.items);
      });
      if (_lastSpokenVoiceResponseId != responseId) {
        _lastSpokenVoiceResponseId = responseId;
        unawaited(_speakBatchSummary(_batchVoiceItems));
      }
      return;
    }

    final normalizedCat = result.normalizedCategory;
    final validWeight = result.validWeightKg;

    String? spokenCategory;
    double? spokenWeight;
    String? spokenPrompt;
    final responseId = ++_voiceResponseSeq;

    setState(() {
      _voicePhase = VoiceIntakePhase.result;
      _voiceResult = result;
      _voiceConfirmed = false;
      _voiceBannerMessage = null;
      // Any non-batch response drops a previously parsed batch so the two
      // intake modes can never be on screen at the same time.
      _batchVoiceItems = const [];

      // --- 1. Voice strictly overrides Edge AI -----------------------------
      // A valid voice category is applied immediately and unconditionally.
      // Any pending Edge AI suggestion is discarded so no "Edge AI vs Voice"
      // chooser is ever shown.
      if (normalizedCat != null) {
        _selectedCategory = normalizedCat;
        _updateSubcategoryForCategory(normalizedCat);
        _categoryRevision++;
        _categoryChosenByUser = true;
        spokenCategory = normalizedCat;
      }

      if (validWeight != null && weightRevAtStart == _weightRevision) {
        _weightUnit = 'kg';
        _weightInputString = validWeight.truncateToDouble() == validWeight
            ? validWeight.toStringAsFixed(0)
            : validWeight.toStringAsFixed(2);
        _manualWeightController.text = _weightInputString;
        _weightRevision++;
        _weightChosenByUser = true;
        spokenWeight = validWeight;
      }

      // --- 2. Merge partial turns with the existing form state -------------
      // Never reset a field that a previous turn already captured.
      final effectiveCategory =
          normalizedCat ?? (_categoryChosenByUser ? _selectedCategory : null);
      final existingWeight =
          _weightChosenByUser && _currentWeightKg > 0 ? _currentWeightKg : null;
      final effectiveWeight = validWeight ?? existingWeight;

      final hasCategory = effectiveCategory != null;
      final hasWeight = effectiveWeight != null && effectiveWeight > 0;
      final isComplete = hasCategory && hasWeight;

      _voiceFieldsComplete = isComplete;

      if (isComplete) {
        // Both fields are filled -> never ask again.
        _voiceClarificationPrompt = null;
        _voiceResult = VoiceLotParseResult(
          transcript: result.transcript,
          category: effectiveCategory,
          weightKg: effectiveWeight,
          confidence: result.confidence,
          status: result.status,
          source: result.source,
          requiresConfirmation: false,
          clarificationPrompt: null,
        );
      } else {
        // Only prompt for whichever field is genuinely still missing.
        _voiceClarificationPrompt =
            !hasCategory ? _missingCategoryPrompt() : _missingWeightPrompt();
        spokenPrompt = _voiceClarificationPrompt;
      }
    });

    // --- 3. TTS at most once per response --------------------------------
    if (_lastSpokenVoiceResponseId != responseId) {
      _lastSpokenVoiceResponseId = responseId;
      if (_voiceFieldsComplete) {
        unawaited(_speakVoiceConfirmation(
          category: spokenCategory,
          weightKg: spokenWeight,
        ));
      } else {
        final prompt = spokenPrompt;
        if (prompt != null) {
          unawaited(_speakClarificationQuestion(prompt));
        }
      }
    }
  }

  String _missingCategoryPrompt() {
    switch (widget.locale) {
      case 'hi':
        return 'माल का प्रकार बताएं — जैसे पीसीबी या केबल?';
      case 'en':
        return 'Which material type — for example PCB or cables?';
      default:
        return 'मालाचा प्रकार सांगा — उदा. पीसीबी किंवा केबल?';
    }
  }

  String _missingWeightPrompt() {
    switch (widget.locale) {
      case 'hi':
        return 'वजन कितना है — किलो में बताएं?';
      case 'en':
        return 'How much does it weigh, in kilograms?';
      default:
        return 'वजन किती आहे — किलोमध्ये सांगा?';
    }
  }

  /// Re-evaluates the clarification prompt after a manual edit so a prompt is
  /// cleared as soon as the user fills the field it was asking for.
  void _refreshClarificationStateAfterManualEdit() {
    if (_voiceResult == null) return;
    final hasCategory = _categoryChosenByUser;
    final hasWeight = _weightChosenByUser && _currentWeightKg > 0;
    if (hasCategory && hasWeight) {
      _voiceClarificationPrompt = null;
      _voiceFieldsComplete = true;
    }
  }

  Future<void> _speakClarificationQuestion(String prompt) async {
    try {
      await widget.audioService.speakCustomText(
        prompt,
        localeOverride: widget.locale,
      );
    } catch (_) {
      // Never block lot intake if TTS or language pack fails
    }
  }

  /// Finalizes the current voice entry: stops TTS, marks the entry confirmed
  /// and drops every clarification prompt so the card goes quiet for good.
  Future<void> _confirmVoiceResult() async {
    try {
      await widget.audioService.stop();
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _voiceConfirmed = true;
      _voiceClarificationPrompt = null;
      _voiceFieldsComplete = true;
      final current = _voiceResult;
      if (current != null) {
        _voiceResult = VoiceLotParseResult(
          transcript: current.transcript,
          category: current.category,
          weightKg: current.weightKg,
          confidence: current.confidence,
          status: current.status,
          source: current.source,
          requiresConfirmation: false,
          clarificationPrompt: null,
        );
      }
    });
    unawaited(HapticService.selectionClick());
  }

  Future<void> _speakVoiceConfirmation({
    String? category,
    double? weightKg,
  }) async {
    final text = VoiceLocalization.buildTtsConfirmation(
      locale: widget.locale,
      resolvedCategory: category,
      resolvedWeightKg: weightKg,
    );
    if (text.isEmpty) return;
    try {
      await widget.audioService.speakCustomText(
        text,
        localeOverride: widget.locale,
      );
    } catch (_) {
      // Never block lot intake if TTS or language pack fails
    }
  }

  double _ratePerKgFor(String category) => _rates[category]?.unitPrice ?? 100.0;

  void _removeBatchVoiceItem(int index) {
    if (index < 0 || index >= _batchVoiceItems.length) return;
    setState(() {
      _batchVoiceItems = List<ParsedVoiceLotItem>.of(_batchVoiceItems)
        ..removeAt(index);
      // Down to a single item -> hand back to the single-item flow cleanly.
      if (_batchVoiceItems.length < 2) {
        _batchVoiceItems = const [];
        _voicePhase = VoiceIntakePhase.idle;
        _voiceResult = null;
      }
    });
    unawaited(HapticService.selectionClick());
  }

  String _batchSummaryText(List<ParsedVoiceLotItem> items) {
    final count = items.length;
    final payout = items
        .fold<double>(
          0.0,
          (acc, item) => acc + (item.weightKg * _ratePerKgFor(item.category)),
        )
        .round();
    switch (widget.locale) {
      case 'hi':
        return '$count आइटम, कुल अनुमानित $payout रुपये। सभी सहेजें?';
      case 'en':
        return '$count items, combined estimated payout $payout rupees. Save all?';
      default:
        return '$count वस्तू, एकूण अंदाजे $payout रुपये. सर्व जतन करायचे?';
    }
  }

  Future<void> _speakBatchSummary(List<ParsedVoiceLotItem> items) async {
    if (items.length < 2) return;
    try {
      await widget.audioService.speakCustomText(
        _batchSummaryText(items),
        localeOverride: widget.locale,
      );
    } catch (_) {
      // Never block lot intake if TTS or language pack fails
    }
  }

  /// Saves one Drift lot per batch item in a single tap, reusing the captured
  /// photos, GPS fix and active recycler/collector selection for every lot.
  Future<void> _saveBatchVoiceLots() async {
    if (_isSavingBatch) return;
    final items = List<ParsedVoiceLotItem>.of(_batchVoiceItems);
    if (items.length < 2) return;

    if (_currentPhotos.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            widget.locale == 'hi'
                ? 'पहले कम से कम एक फोटो लें'
                : (widget.locale == 'en'
                    ? 'Capture at least one photo first'
                    : 'प्रथम किमान एक फोटो घ्या'),
          ),
          backgroundColor: AppTheme.dangerRed,
        ),
      );
      return;
    }

    setState(() {
      _isSavingBatch = true;
    });

    try {
      final lat = _currentLocation?.latitude ?? 19.6967;
      final lng = _currentLocation?.longitude ?? 72.7699;
      final photoHashes = _currentPhotos.map((p) => p.sha256Hash).toList();
      final effectiveCollectorId = widget.collectorId ??
          (_activeCollectorId != 'KC-C-COLLECTOR'
              ? _activeCollectorId
              : await SessionService.getOrCreateCollectorId());

      final saved = <String>[];
      for (final item in items) {
        final category = item.normalizedCategory;
        final weight = item.validWeightKg;
        if (category == null || weight == null || weight <= 0) continue;

        final draft = LotItemDraft(
          id: 'ITEM_BATCH_${DateTime.now().microsecondsSinceEpoch}_${saved.length}',
          category: category,
          subCategory: null,
          condition: _selectedCondition,
          weightKg: weight,
          weightUnit: 'kg',
          unitPrice: _ratePerKgFor(category),
          minPricePerKg: _rates[category]?.minPrice ?? 90.0,
          maxPricePerKg: _rates[category]?.maxPrice ?? 110.0,
          photos: List<ProcessedPhoto>.from(_currentPhotos),
        );

        final createdLot = await widget.lotRepository.createLotOffline(
          collectorId: effectiveCollectorId,
          category: category,
          weightKg: weight,
          quotedPrice: draft.estimatedTotalValue,
          latitude: lat,
          longitude: lng,
          photoHashes: photoHashes,
          items: [draft],
          condition: _selectedCondition.dbValue,
          notes: item.rawSegment.isNotEmpty
              ? 'Batch voice intake: ${item.rawSegment}'
              : null,
        );
        saved.add(createdLot.lotId);
        widget.onLotSaved?.call(createdLot);
      }

      await HapticService.heavyImpact();

      if (!mounted) return;
      setState(() {
        _batchVoiceItems = const [];
        _voiceResult = null;
        _voiceConfirmed = false;
        _voicePhase = VoiceIntakePhase.idle;
        _voiceBannerMessage = null;
        _voiceClarificationPrompt = null;
        _voiceFieldsComplete = false;
        _currentPhotos.clear();
        _weightInputString = '0';
        _manualWeightController.text = '0';
      });

      unawaited(widget.audioService.speakCustomText(
        widget.locale == 'hi'
            ? '${saved.length} लॉट सहेजे गए'
            : (widget.locale == 'en'
                ? '${saved.length} lots saved'
                : '${saved.length} लॉट जतन झाले'),
        localeOverride: widget.locale,
      ));

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          key: const Key('batch_saved_snackbar'),
          content: Text('Saved ${saved.length} lots to sync queue'),
          backgroundColor: AppTheme.greenGoEarn,
          duration: const Duration(seconds: 4),
        ),
      );
    } catch (e) {
      // ignore: avoid_print
      print('[AddLotScreen] Batch voice save failed: $e');
    } finally {
      if (mounted) {
        setState(() {
          _isSavingBatch = false;
        });
      }
    }
  }

  /// Merges every batch voice item into ONE consolidated Drift lot + outbox
  /// entry, instead of N separate lots.
  Future<void> _saveCombinedBatchVoiceLot() async {
    if (_isSavingBatch) return;
    final items = List<ParsedVoiceLotItem>.of(_batchVoiceItems);
    if (items.length < 2) return;

    if (_currentPhotos.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            widget.locale == 'hi'
                ? 'पहले कम से कम एक फोटो लें'
                : (widget.locale == 'en'
                    ? 'Capture at least one photo first'
                    : 'प्रथम किमान एक फोटो घ्या'),
          ),
          backgroundColor: AppTheme.dangerRed,
        ),
      );
      return;
    }

    setState(() {
      _isSavingBatch = true;
    });

    try {
      final lat = _currentLocation?.latitude ?? 19.6967;
      final lng = _currentLocation?.longitude ?? 72.7699;
      final photoHashes = _currentPhotos.map((p) => p.sha256Hash).toList();
      final effectiveCollectorId = widget.collectorId ??
          (_activeCollectorId != 'KC-C-COLLECTOR'
              ? _activeCollectorId
              : await SessionService.getOrCreateCollectorId());

      // Sum weight and payout across every parsed item.
      var totalWeightKg = 0.0;
      var totalPayout = 0.0;
      final categories = <String>{};
      final manifestParts = <String>[];
      for (final item in items) {
        final category = item.normalizedCategory;
        final weight = item.validWeightKg;
        if (category == null || weight == null || weight <= 0) continue;
        totalWeightKg += weight;
        totalPayout += weight * _ratePerKgFor(category);
        categories.add(category);
        manifestParts.add(
          '${VoiceLocalization.localizedCategoryName(category, 'en')} '
          '${weight.toStringAsFixed(1)} kg',
        );
      }

      if (manifestParts.isEmpty || totalWeightKg <= 0) return;

      // Shared canonical category when every item matches, else Mixed Plastics.
      final combinedCategory =
          categories.length == 1 ? categories.first : 'Mixed_Plastics';
      final manifestNote = 'Combined batch (${manifestParts.length} items): '
          '${manifestParts.join(', ')}';

      final draft = LotItemDraft(
        id: 'ITEM_COMBINED_${DateTime.now().microsecondsSinceEpoch}',
        category: combinedCategory,
        subCategory: null,
        condition: _selectedCondition,
        weightKg: totalWeightKg,
        weightUnit: 'kg',
        unitPrice: totalWeightKg > 0 ? totalPayout / totalWeightKg : 0.0,
        minPricePerKg: _rates[combinedCategory]?.minPrice ?? 90.0,
        maxPricePerKg: _rates[combinedCategory]?.maxPrice ?? 110.0,
        photos: List<ProcessedPhoto>.from(_currentPhotos),
      );

      final createdLot = await widget.lotRepository.createLotOffline(
        collectorId: effectiveCollectorId,
        category: combinedCategory,
        weightKg: totalWeightKg,
        quotedPrice: totalPayout,
        latitude: lat,
        longitude: lng,
        photoHashes: photoHashes,
        items: [draft],
        condition: _selectedCondition.dbValue,
        notes: manifestNote,
      );
      widget.onLotSaved?.call(createdLot);

      await HapticService.heavyImpact();

      if (!mounted) return;
      setState(() {
        _batchVoiceItems = const [];
        _voiceResult = null;
        _voiceConfirmed = false;
        _voicePhase = VoiceIntakePhase.idle;
        _voiceBannerMessage = null;
        _voiceClarificationPrompt = null;
        _voiceFieldsComplete = false;
        _currentPhotos.clear();
        _weightInputString = '0';
        _manualWeightController.text = '0';
      });

      unawaited(widget.audioService.speakCustomText(
        widget.locale == 'hi'
            ? 'संयुक्त लॉट सहेजा गया, ${totalWeightKg.toStringAsFixed(1)} किलो'
            : (widget.locale == 'en'
                ? 'Combined lot saved, ${totalWeightKg.toStringAsFixed(1)} kilograms'
                : 'एकत्रित लॉट जतन झाला, ${totalWeightKg.toStringAsFixed(1)} किलो'),
        localeOverride: widget.locale,
      ));

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          key: const Key('combined_batch_saved_snackbar'),
          content: Text(
            'Saved 1 combined lot (${totalWeightKg.toStringAsFixed(1)} kg) to sync queue',
          ),
          backgroundColor: AppTheme.greenGoEarn,
          duration: const Duration(seconds: 4),
        ),
      );
    } catch (e) {
      // ignore: avoid_print
      print('[AddLotScreen] Combined batch save failed: $e');
    } finally {
      if (mounted) {
        setState(() {
          _isSavingBatch = false;
        });
      }
    }
  }

  Widget _buildDualIntakeButtons(String locale) {
    final isProcessing = _voicePhase == VoiceIntakePhase.processing;
    return Row(
      children: [
        Expanded(
          child: SizedBox(
            height: 56,
            child: OutlinedButton.icon(
              key: const Key('btn_scan_edge_ai'),
              onPressed: _handleCapturePhoto,
              style: OutlinedButton.styleFrom(
                side: const BorderSide(color: AppTheme.greenGoEarn, width: 2),
                backgroundColor: Colors.white,
                foregroundColor: AppTheme.greenGoEarn,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              icon: const Icon(Icons.document_scanner_rounded, size: 22),
              label: Text(
                VoiceLocalization.scanWithEdgeAiLabel(locale),
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: SizedBox(
            height: 56,
            child: ElevatedButton.icon(
              key: const Key('btn_speak_to_fill'),
              onPressed: isProcessing ? null : _handleVoiceIntakeTap,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0284C7),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              icon: const Icon(Icons.mic_rounded, size: 22),
              label: Text(
                VoiceLocalization.speakToFillLabel(locale),
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Lists every bundled pickup's code, item summary and attached photo count
  /// so the collector can review the combined contents before saving one lot.
  Widget _buildBundledManifestCard(String locale) {
    final bundled = widget.bundledPickups;
    if (bundled == null || bundled.isEmpty) return const SizedBox.shrink();
    final isMr = locale == 'mr';
    final isHi = locale == 'hi';
    final title = isMr
        ? 'एकत्रित लॉट मॅनिफेस्ट (${bundled.count} पिकअप)'
        : (isHi
            ? 'एक साथ लॉट मैनिफेस्ट (${bundled.count} पिकअप)'
            : 'Bundled Lot Manifest (${bundled.count} Pickups)');
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Container(
        key: const Key('bundled_manifest_card'),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFF8B5CF6), width: 1.5),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.receipt_long_rounded,
                    color: Color(0xFF6D28D9), size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w900,
                      color: Color(0xFF6D28D9),
                    ),
                  ),
                ),
                Text(
                  '${bundled.combinedPhotoPaths.length} / '
                  '${BundledPickupSelection.maxPhotos} '
                  '${isMr ? 'फोटो' : (isHi ? 'फोटो' : 'photos')}',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.textMuted,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            ...bundled.itemSummaries.map(
              (summary) => Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('•  ',
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w900,
                            color: Color(0xFF6D28D9))),
                    Expanded(
                      child: Text(
                        summary,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              isMr
                  ? 'सर्व निवडलेले पिकअप एकाच रीसायकलर लॉटमध्ये जतन होतील.'
                  : (isHi
                      ? 'सभी चुने गए पिकअप एक ही रीसायक्लर लॉट में सहेजे जाएंगे।'
                      : 'All selected pickups are saved as one recycler lot.'),
              style: const TextStyle(
                fontSize: 11,
                fontStyle: FontStyle.italic,
                color: AppTheme.textMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBundledPickupBadge(String locale) {
    final bundled = widget.bundledPickups;
    if (bundled == null || bundled.isEmpty) return const SizedBox.shrink();
    final isMr = locale == 'mr';
    final isHi = locale == 'hi';
    final title = isMr
        ? 'एकत्रित पिकअप (${bundled.count})'
        : (isHi
            ? 'एक साथ किए गए पिकअप (${bundled.count})'
            : 'Bundled Pickups (${bundled.count})');
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Container(
        key: const Key('bundled_pickup_badge'),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0xFFF0FDF4),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppTheme.greenGoEarn, width: 1.5),
        ),
        child: Row(
          children: [
            const Icon(Icons.merge_type_rounded,
                color: AppTheme.greenGoEarn, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w900,
                      color: AppTheme.greenGoEarn,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${bundled.codesLabel} • ${bundled.totalWeightKg.toStringAsFixed(1)} kg',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textMuted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildVoiceStatusArea(String locale) {
    if (_voicePhase == VoiceIntakePhase.processing) {
      return Padding(
        key: const Key('voice_inline_processing'),
        padding: const EdgeInsets.only(top: 12),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFFE0F2FE),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFF38BDF8)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      color: Color(0xFF0284C7),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      VoiceLocalization.processingLabel(locale),
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF0369A1),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const LinearProgressIndicator(
                color: Color(0xFF0284C7),
                backgroundColor: Colors.white,
              ),
            ],
          ),
        ),
      );
    }

    if (_voiceBannerMessage != null) {
      return Padding(
        key: const Key('voice_error_banner'),
        padding: const EdgeInsets.only(top: 12),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFFFEF3C7),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFF59E0B), width: 1.5),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.info_outline_rounded,
                    color: Color(0xFFB45309),
                    size: 22,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _voiceBannerMessage!,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF92400E),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (_voiceBannerPermanentDenial)
                    TextButton(
                      onPressed: () {
                        unawaited(
                            _voicePermissionGateway.openAppSettingsPage());
                      },
                      child: Text(
                        locale == 'en' ? 'Open Settings' : 'सेटिंग्ज उघडा',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  TextButton(
                    key: const Key('btn_voice_manual_dismiss'),
                    onPressed: () {
                      setState(() {
                        _voiceBannerMessage = null;
                        _voicePhase = VoiceIntakePhase.idle;
                      });
                    },
                    child: Text(
                      locale == 'en'
                          ? 'Enter Manually'
                          : (locale == 'hi' ? 'मैन्युअल भरें' : 'हाताने भरा'),
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    key: const Key('btn_voice_retry'),
                    onPressed: _handleVoiceIntakeTap,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0284C7),
                      foregroundColor: Colors.white,
                    ),
                    child: Text(
                      locale == 'en'
                          ? 'Retry'
                          : (locale == 'hi'
                              ? 'पुनः प्रयास'
                              : 'पुन्हा प्रयत्न करा'),
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    if (_batchVoiceItems.length >= 2) {
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: MultiItemVoiceCard(
          locale: locale,
          items: _batchVoiceItems,
          transcript: null,
          isSaving: _isSavingBatch,
          ratePerKg: _ratePerKgFor,
          onRemoveItem: _removeBatchVoiceItem,
          onSaveAll: () {
            unawaited(_saveBatchVoiceLots());
          },
          onCombineSingleLot: () {
            unawaited(_saveCombinedBatchVoiceLot());
          },
          onReRecord: _handleVoiceIntakeTap,
        ),
      );
    }

    if (_voiceResult != null) {
      // A finalized entry collapses into a quiet, non-blocking confirmed chip
      // so it never asks "is it correct?" again.
      if (_voiceConfirmed) {
        return Padding(
          padding: const EdgeInsets.only(top: 12),
          child: _buildVoiceConfirmedChip(locale),
        );
      }

      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: VoiceConfirmationCard(
          locale: locale,
          transcript: _voiceResult!.transcript,
          displayCategory: _categoryChosenByUser ? _selectedCategory : null,
          displayWeightKg: _currentWeightKg > 0 ? _currentWeightKg : null,
          estimatedPayoutInr: _currentEstimatedValue,
          isConfirmed: false,
          clarificationPrompt: _voiceClarificationPrompt,
          onConfirm: () {
            unawaited(_confirmVoiceResult());
          },
          onSpeakAgain: _handleVoiceIntakeTap,
          onReplayAudio: () {
            unawaited(_speakVoiceConfirmation(
              category: _categoryChosenByUser ? _selectedCategory : null,
              weightKg: _currentWeightKg > 0 ? _currentWeightKg : null,
            ));
          },
        ),
      );
    }

    return const SizedBox.shrink();
  }

  Widget _buildVoiceConfirmedChip(String locale) {
    final isHi = locale == 'hi';
    final isEn = locale == 'en';
    final summary = <String>[
      if (_categoryChosenByUser)
        VoiceLocalization.localizedCategoryName(_selectedCategory, locale),
      if (_currentWeightKg > 0)
        '${_currentWeightKg.truncateToDouble() == _currentWeightKg ? _currentWeightKg.toStringAsFixed(0) : _currentWeightKg.toStringAsFixed(2)} kg',
    ].join(', ');

    return Container(
      key: const Key('voice_confirmed_chip'),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppTheme.greenGoEarnLight,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.greenGoEarn, width: 1.5),
      ),
      child: Row(
        children: [
          const Icon(Icons.check_circle_rounded,
              color: AppTheme.greenGoEarn, size: 22),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              summary.isEmpty
                  ? (isHi
                      ? 'पुष्ट किया गया'
                      : (isEn ? 'Confirmed' : 'पक्के झाले'))
                  : (isHi
                      ? 'पुष्ट किया गया: $summary'
                      : (isEn
                          ? 'Confirmed: $summary'
                          : 'पक्के झाले: $summary')),
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: AppTheme.greenGoEarn,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
