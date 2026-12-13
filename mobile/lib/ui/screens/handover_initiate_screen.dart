import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/audio/audio_service.dart';
import '../../core/handover/offline_handover_service.dart';
import '../../core/haptics/haptic_service.dart';
import '../../core/services/location_service.dart';
import '../../core/theme/app_theme.dart';
import '../../data/local_database.dart';
import '../widgets/big_keypad.dart';
import '../widgets/handover_receipt_card.dart';
import '../widgets/speaker_button.dart';
import 'recycler_confirm_screen.dart';

class HandoverInitiateScreen extends StatefulWidget {
  const HandoverInitiateScreen({
    super.key,
    required this.lotId,
    required this.initialWeightKg,
    required this.category,
    required this.recyclerName,
    required this.quotedPrice,
    required this.db,
    required this.audioService,
    this.recyclerId,
    this.locale = 'mr',
    this.initialGpsLat,
    this.initialGpsLng,
    this.handoverService,
    this.autoGenerateQr = true,
  });

  final String lotId;
  final double initialWeightKg;
  final String category;
  final String? recyclerId;
  final String recyclerName;
  final double quotedPrice;
  final AppDatabase db;
  final AudioFeedbackService audioService;
  final String locale;
  final double? initialGpsLat;
  final double? initialGpsLng;
  final OfflineHandoverService? handoverService;
  final bool autoGenerateQr;

  @override
  State<HandoverInitiateScreen> createState() => _HandoverInitiateScreenState();
}

class _HandoverInitiateScreenState extends State<HandoverInitiateScreen> {
  late final OfflineHandoverService _handoverService;
  late String _weightInputString;
  bool _isQrGenerated = false;
  bool _isSyncedToCloud = false;
  bool _isSyncingToCloud = true;
  bool _recyclerConfirmed = false;
  bool _collectorConfirmed = false;
  double? _measuredWeightKg;
  double? _finalPrice;
  Timer? _statusPollTimer;
  HandoverInitiateResult? _handoverResult;

  bool get _isTestEnv => WidgetsBinding.instance.runtimeType.toString().contains('Test');

  @override
  void dispose() {
    _statusPollTimer?.cancel();
    super.dispose();
  }

  void _startStatusPolling(String refNo) {
    if (_isTestEnv || _collectorConfirmed) return;
    _statusPollTimer?.cancel();
    unawaited(_refreshRemoteStatus(refNo));
    _statusPollTimer = Timer.periodic(
      const Duration(seconds: 8),
      (_) => unawaited(_refreshRemoteStatus(refNo)),
    );
  }

  Future<void> _refreshRemoteStatus(String refNo) async {
    final data = await _handoverService.fetchRemoteHandoverStatus(refNo);
    if (!mounted || data == null) return;
    final recConf = data['recycler_confirmed'] == true;
    final colConf = data['collector_confirmed'] == true;
    setState(() {
      _recyclerConfirmed = recConf;
      _collectorConfirmed = colConf;
      _measuredWeightKg = (data['measured_weight_kg'] as num?)?.toDouble() ?? _measuredWeightKg;
      _finalPrice = (data['final_price'] as num?)?.toDouble() ?? _finalPrice;
    });
    if (_collectorConfirmed) {
      _statusPollTimer?.cancel();
    }
  }

  @override
  void initState() {
    super.initState();
    _handoverService =
        widget.handoverService ?? OfflineHandoverService(widget.db);
    _weightInputString = widget.initialWeightKg.toStringAsFixed(
        widget.initialWeightKg.truncateToDouble() == widget.initialWeightKg
            ? 0
            : 1);
    if (widget.autoGenerateQr) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _generateHandoverQR();
      });
    }
  }

  double get _currentWeight =>
      double.tryParse(_weightInputString) ?? widget.initialWeightKg;

  void _onDigitPressed(String digit) {
    HapticService.lightImpact();
    setState(() {
      if (_weightInputString == '0' && digit != '.') {
        _weightInputString = digit;
      } else if (digit == '.' && _weightInputString.contains('.')) {
        return;
      } else {
        _weightInputString += digit;
      }
    });
  }

  void _onBackspacePressed() {
    HapticService.lightImpact();
    setState(() {
      if (_weightInputString.isNotEmpty) {
        _weightInputString =
            _weightInputString.substring(0, _weightInputString.length - 1);
        if (_weightInputString.isEmpty) _weightInputString = '0';
      }
    });
  }

  Future<void> _generateHandoverQR() async {
    final existing = await _handoverService.getExistingHandover(widget.lotId);
    if (existing != null) {
      final synced = await _handoverService.isHandoverSynced(widget.lotId);
      if (mounted) {
        setState(() {
          _handoverResult = existing;
          _isQrGenerated = true;
          _isSyncedToCloud = synced;
          _isSyncingToCloud = !synced;
        });
      }
      if (!synced) {
        unawaited(
          _handoverService
              .retryHandoverSync(existing.handoverRefNo,
                  recyclerId: widget.recyclerId)
              .then((ok) {
            if (mounted) {
              setState(() {
                _isSyncedToCloud = ok;
                _isSyncingToCloud = false;
              });
            }
          }),
        );
      }
      _startStatusPolling(existing.handoverRefNo);
      return;
    }

    await HapticService.heavyImpact();
    double gpsLat = widget.initialGpsLat ?? 0.0;
    double gpsLng = widget.initialGpsLng ?? 0.0;
    if (widget.initialGpsLat == null || widget.initialGpsLng == null) {
      final loc = await const LocationService().getCurrentOrFallbackLocation();
      if (loc.source != 'pending') {
        gpsLat = loc.latitude;
        gpsLng = loc.longitude;
      } else {
        final str = await LocationService.getCurrentLocationString();
        final coords = LocationService.parseCoordinates(str);
        if (coords != null) {
          gpsLat = coords.latitude;
          gpsLng = coords.longitude;
        }
      }
    }

    final result = await _handoverService.initiateHandover(
      lotId: widget.lotId,
      weightKg: _currentWeight,
      photoHashes: ['photo_hash_fresh_01'],
      gpsLat: gpsLat,
      gpsLng: gpsLng,
      recyclerId: widget.recyclerId,
      onSyncComplete: (synced) {
        if (!mounted) return;
        setState(() {
          _isSyncedToCloud = synced;
          _isSyncingToCloud = false;
        });
      },
    );

    if (mounted) {
      setState(() {
        _handoverResult = result;
        _isQrGenerated = true;
      });
      _startStatusPolling(result.handoverRefNo);

      unawaited(widget.audioService.speakCustomText(
        widget.locale == 'hi'
            ? 'हस्तांतरण क्यूआर कोड तैयार है। रीसायकलर को स्कैन करने दें।'
            : 'हस्तांतरण क्यूआर कोड तयार आहे. रीसायकलरला स्कॅन करू द्या.',
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final locale = widget.locale;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          locale == 'hi'
              ? 'माल हस्तांतरण (Handover)'
              : (locale == 'en' ? 'Lot Handover' : 'माल हस्तांतरण (Handover)'),
          style: const TextStyle(fontWeight: FontWeight.w900),
        ),
        actions: [
          SpeakerButton(
            promptKey: 'tabAddLot',
            audioService: widget.audioService,
            tooltip: 'सूचना ऐका',
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
          child: _isQrGenerated && _handoverResult != null
              ? _buildQrDisplayView(locale)
              : _buildPreparationView(locale),
        ),
      ),
    );
  }

  Widget _buildPreparationView(String locale) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.grey.shade300),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.04),
                blurRadius: 6,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'लॉट: ${widget.lotId}',
                    style: const TextStyle(
                        fontWeight: FontWeight.w900, fontSize: 16),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFEF3C7),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Text(
                      'जुळलेला (Matched)',
                      style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                          color: Color(0xFFB45309)),
                    ),
                  ),
                ],
              ),
              const Divider(height: 20),
              _buildSummaryRow(
                  locale == 'hi' ? 'सामग्री प्रकार' : 'मालाचा प्रकार',
                  widget.category),
              const SizedBox(height: 6),
              _buildSummaryRow(
                  locale == 'hi' ? 'खरीदार रीसायकलर' : 'खरेदीदार रीसायकलर',
                  widget.recyclerName),
              const SizedBox(height: 6),
              _buildSummaryRow(
                  locale == 'hi' ? 'अनुमानित मूल्य' : 'अंदाजे किंमत',
                  '₹${widget.quotedPrice.toStringAsFixed(0)}'),
            ],
          ),
        ),
        const SizedBox(height: 18),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.grey.shade300),
          ),
          child: Column(
            children: [
              Text(
                locale == 'hi' ? 'अंतिम वजन दर्ज करें' : 'हस्तांतरण वजन तपासा',
                style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.textMuted),
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    _weightInputString,
                    key: const Key('final_weight_display'),
                    style: const TextStyle(
                      fontSize: 36,
                      fontWeight: FontWeight.w900,
                      color: AppTheme.greenGoEarn,
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Text('kg',
                      style:
                          TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        BigKeypad(
          onDigitPressed: _onDigitPressed,
          onBackspacePressed: _onBackspacePressed,
          onSubmitPressed: _generateHandoverQR,
          showSubmit: false,
        ),
        const SizedBox(height: 18),
        SizedBox(
          height: 60,
          child: ElevatedButton.icon(
            key: const Key('generate_qr_button'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.greenGoEarn,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)),
            ),
            onPressed: _generateHandoverQR,
            icon: const Icon(Icons.qr_code_2_rounded, size: 30),
            label: Text(
              locale == 'hi'
                  ? 'हस्तांतरण क्यूआर कोड बनाएं (Generate QR)'
                  : (locale == 'en'
                      ? 'Generate Handover QR'
                      : 'हस्तांतरण QR कोड तयार करा'),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildQrDisplayView(String locale) {
    final result = _handoverResult!;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: AppTheme.greenGoEarn, width: 2),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.08),
                blurRadius: 12,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Column(
            children: [
              Text(
                locale == 'hi'
                    ? 'रीसायकलर को यह कोड स्कैन करने दें'
                    : (locale == 'en'
                        ? 'Show this QR / 6-char code to the Authorized Recycler'
                        : 'रीसायकलरला हा कोड स्कॅन करू द्या'),
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              Container(
                key: const Key('handover_qr_image'),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: Colors.grey.shade300, width: 1.5),
                ),
                child: QrImageView(
                  data: result.qrPayload,
                  version: QrVersions.auto,
                  size: 220.0,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                locale == 'hi'
                    ? 'या 6-अंकों का संदर्भ कोड बताएं:'
                    : (locale == 'en'
                        ? 'Or share this 6-character reference code:'
                        : 'किंवा खालील ६-अक्षरी कोड सांगा:'),
                style: const TextStyle(
                    fontSize: 13,
                    color: AppTheme.textMuted,
                    fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 6),
              Container(
                key: const Key('handover_short_code_badge'),
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(14),
                  border:
                      Border.all(color: const Color(0xFF94A3B8), width: 1.5),
                ),
                child: Text(
                  result.handoverRefNo.split('').join(' '),
                  key: const Key('handover_short_code_text'),
                  style: const TextStyle(
                    fontSize: 32,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 6.0,
                    color: Color(0xFF0F172A),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              InkWell(
                onTap: _isSyncedToCloud || _isSyncingToCloud
                    ? null
                    : () async {
                        setState(() => _isSyncingToCloud = true);
                        final ok = await _handoverService.retryHandoverSync(
                          result.handoverRefNo,
                          recyclerId: widget.recyclerId,
                        );
                        if (mounted) {
                          setState(() {
                            _isSyncedToCloud = ok;
                            _isSyncingToCloud = false;
                          });
                        }
                      },
                borderRadius: BorderRadius.circular(20),
                child: Container(
                  key: const Key('handover_sync_status_badge'),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: _isSyncedToCloud
                        ? const Color(0xFFDCFCE7)
                        : const Color(0xFFFEF3C7),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: _isSyncedToCloud
                          ? const Color(0xFF16A34A)
                          : const Color(0xFFD97706),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _isSyncedToCloud
                            ? Icons.cloud_done_rounded
                            : (_isSyncingToCloud
                                ? Icons.cloud_upload_rounded
                                : Icons.cloud_off_rounded),
                        size: 16,
                        color: _isSyncedToCloud
                            ? const Color(0xFF16A34A)
                            : const Color(0xFFB45309),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        _isSyncedToCloud
                            ? 'Synced to Cloud'
                            : (_isSyncingToCloud
                                ? 'Syncing to Cloud...'
                                : 'Queued Offline (Tap to Retry)'),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: _isSyncedToCloud
                              ? const Color(0xFF16A34A)
                              : const Color(0xFFB45309),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.shield_rounded,
                      color: AppTheme.greenGoEarn, size: 18),
                  const SizedBox(width: 6),
                  Text(
                    locale == 'hi'
                        ? 'ऑफलाइन सुरक्षित (HMAC-SHA256 डिजिटल स्वाक्षरी)'
                        : 'ऑफलाइन सुरक्षित (HMAC-SHA256 डिजिटल सही)',
                    style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.greenGoEarn),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Strict Double-Confirmation Guard (TC-A03):
        // Collector cannot confirm handover before Authorized Recycler verifies on Portal
        if (_collectorConfirmed)
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFDCFCE7),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFF16A34A), width: 1.5),
            ),
            child: const Row(
              children: [
                Icon(Icons.verified_rounded, color: Color(0xFF16A34A), size: 24),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Double Confirmed & Paid! (दुहेरी पुष्टी पूर्ण)',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w900,
                      color: Color(0xFF166534),
                    ),
                  ),
                ),
              ],
            ),
          )
        else if (_recyclerConfirmed)
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFECFDF5),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFF10B981), width: 1.5),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  locale == 'hi'
                      ? 'रीसायकलर ने वजन (${(_measuredWeightKg ?? result.weightKg).toStringAsFixed(1)} kg) और ₹${(_finalPrice ?? widget.quotedPrice).toStringAsFixed(0)} सत्यापित किए हैं।'
                      : (locale == 'en'
                          ? 'Recycler verified weight (${(_measuredWeightKg ?? result.weightKg).toStringAsFixed(1)} kg) & payout ₹${(_finalPrice ?? widget.quotedPrice).toStringAsFixed(0)}.'
                          : 'रीसायकलरने वजन (${(_measuredWeightKg ?? result.weightKg).toStringAsFixed(1)} kg) आणि ₹${(_finalPrice ?? widget.quotedPrice).toStringAsFixed(0)} तपासले आहेत.'),
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF065F46),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 56,
                  child: ElevatedButton.icon(
                    key: const Key('btn_confirm_payment_received'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.greenGoEarn,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: () async {
                      final messenger = ScaffoldMessenger.of(context);
                      await HapticService.heavyImpact();
                      await _handoverService.collectorConfirmSettlement(widget.lotId);
                      if (mounted) {
                        setState(() => _collectorConfirmed = true);
                        _statusPollTimer?.cancel();
                        messenger.showSnackBar(
                          const SnackBar(
                            backgroundColor: AppTheme.greenGoEarn,
                            content: Text('Payment & Handover Double Confirmed!'),
                          ),
                        );
                      }
                    },
                    icon: const Icon(Icons.verified_rounded),
                    label: Text(
                      locale == 'en'
                          ? 'Confirm Payment Received'
                          : 'Confirm Payment Received (पैसे मिळाल्याची पुष्टी करा)',
                      style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13),
                    ),
                  ),
                ),
              ],
            ),
          )
        else
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFFFFBEB),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFFBBF24), width: 1.5),
            ),
            child: Row(
              children: [
                const Icon(Icons.hourglass_top_rounded,
                    color: Color(0xFFD97706), size: 24),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    locale == 'hi'
                        ? 'रीसायकलर द्वारा पोर्टल पर सत्यापन के बाद आपको भुगतान पुष्टि का विकल्प मिलेगा।'
                        : (locale == 'en'
                            ? 'Awaiting Authorized Recycler verification on portal. You will be prompted to double-confirm once verified.'
                            : 'रीसायकलरने पोर्टलवर तपासणी केल्यानंतर आपल्याला पेमेंट पुष्टीचा पर्याय दिसेल.'),
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF92400E),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Refresh',
                  onPressed: () => _refreshRemoteStatus(result.handoverRefNo),
                  icon: const Icon(Icons.refresh_rounded, color: Color(0xFFD97706)),
                ),
              ],
            ),
          ),
        const SizedBox(height: 18),

        HandoverReceiptCard(
          lotId: widget.lotId,
          handoverRefNo: result.handoverRefNo,
          qrPayload: result.qrPayload,
          category: widget.category,
          weightKg: result.weightKg,
          recyclerName: widget.recyclerName,
          timestamp: result.timestamp,
          locale: locale,
        ),

        // Debug/QA simulation button only (hidden in release APK so collectors cannot self-confirm)
        if (kDebugMode) ...[
          const SizedBox(height: 18),
          SizedBox(
            height: 56,
            child: OutlinedButton.icon(
              key: const Key('simulate_recycler_confirm_button'),
              style: OutlinedButton.styleFrom(
                side: const BorderSide(color: Color(0xFF047857), width: 2),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16)),
              ),
              onPressed: () async {
                await HapticService.selectionClick();
                if (!mounted) return;
                final confirmed = await Navigator.of(context).push<bool>(
                  MaterialPageRoute(
                    builder: (_) => RecyclerConfirmScreen(
                      handoverRefNo: result.handoverRefNo,
                      qrPayload: result.qrPayload,
                      collectorWeightKg: result.weightKg,
                      lotId: widget.lotId,
                      db: widget.db,
                      audioService: widget.audioService,
                      locale: locale,
                    ),
                  ),
                );
                if (confirmed == true && mounted) {
                  Navigator.of(context).pop(true);
                }
              },
              icon: const Icon(Icons.storefront_rounded,
                  color: AppTheme.greenGoEarn, size: 26),
              label: Text(
                locale == 'hi'
                    ? 'रीसायकलर पुष्टि स्क्रीन (Recycler Confirm)'
                    : 'रीसायकलर पावती पुष्टी (Recycler Confirm)',
                style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                    color: AppTheme.greenGoEarn),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildSummaryRow(String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label,
            style: const TextStyle(fontSize: 14, color: AppTheme.textMuted)),
        Text(value,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
      ],
    );
  }
}
