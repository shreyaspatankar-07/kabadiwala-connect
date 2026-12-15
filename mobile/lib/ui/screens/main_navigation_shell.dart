import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:drift/drift.dart' show Value, countAll;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/audio/audio_service.dart';
import '../../core/auth/session_service.dart';
import '../../core/config/app_config.dart';
import '../../core/handover/offline_handover_service.dart';
import '../../core/haptics/haptic_service.dart';
import '../../core/services/location_service.dart';
import '../../core/theme/app_theme.dart';
import '../../data/local_database.dart';
import '../../data/models/pickup_request_model.dart';
import '../../data/providers/pickup_provider.dart';
import '../../data/repositories/ledger_repository.dart';
import '../../data/repositories/lot_repository.dart';
import '../../data/repositories/price_repository.dart';
import '../../data/sync/sync_engine.dart';
import '../../main.dart' show appLocaleProvider;
import '../widgets/demo_banner.dart';
import '../widgets/pickup_alert_dialog.dart';
import '../widgets/speaker_button.dart';
import '../widgets/sync_status_badge.dart';
import 'add_lot_screen.dart';
import 'earnings_screen.dart';
import 'price_board_screen.dart';
import 'privacy_screen.dart';
import 'profile_screen.dart';
import 'safety_screen.dart';

/// Bottom Navigation Shell with 5 tabs:
/// 1. Add Lot (माल जोडा / माल जोड़ें)
/// 2. Price Board (दर फलक / भाव सूची)
/// 3. Earnings (कमाई)
/// 4. Safety (सुरक्षा)
/// 5. Profile (प्रोफाइल / प्रोफ़ाइल / Profile)
class MainNavigationShell extends StatefulWidget {
  const MainNavigationShell({
    super.key,
    required this.audioService,
    this.initialLocale = 'mr',
    this.onLocaleChanged,
    this.lotRepository,
    this.priceRepository,
    this.db,
    this.ledgerRepository,
    this.pickupNotifier,
  });

  final AudioFeedbackService audioService;
  final String initialLocale;
  final ValueChanged<String>? onLocaleChanged;
  final LotRepository? lotRepository;
  final PriceRepository? priceRepository;
  final AppDatabase? db;
  final LedgerRepository? ledgerRepository;
  final PickupDispatchNotifier? pickupNotifier;

  @override
  State<MainNavigationShell> createState() => _MainNavigationShellState();
}

class _MainNavigationShellState extends State<MainNavigationShell> {
  static const String _handledPickupsPrefsKey = 'kc_handled_pickup_ids_v1';

  int _currentIndex = 0;
  bool _isOnline = true;
  int _pendingCount = 0;
  String _activeCollectorId = 'KC-C-COLLECTOR';
  late String _activeLocale;
  String _operatingDistrict = 'Palghar';

  late final AppDatabase _db;
  late final bool _ownsDb;
  late final LedgerRepository _ledgerRepo;
  late final PriceRepository _priceRepo;
  SyncEngine? _syncEngine;
  StreamSubscription<SyncEngineState>? _syncSub;
  RealtimeChannel? _pickupRealtimeChannel;
  RealtimeChannel? _txRealtimeChannel;
  Timer? _pickupPollTimer;
  PickupDispatchNotifier? _fallbackPickupNotifier;
  bool _isPickupDialogOpen = false;
  bool _isSettlementDialogOpen = false;
  final Set<String> _promptedSettlementLotIds = <String>{};
  final Set<String> _handledPickupIds = <String>{};

  final List<String> _tabPromptKeys = [
    'tabAddLot',
    'tabPriceBoard',
    'tabEarnings',
    'tabSafety',
    'tabSafety',
  ];

  bool get _isTestEnv {
    try {
      if (Platform.environment.containsKey('FLUTTER_TEST')) return true;
    } catch (_) {}
    return WidgetsBinding.instance.runtimeType.toString().contains('Test');
  }

  PickupDispatchNotifier _resolvePickupNotifier() {
    if (widget.pickupNotifier != null) return widget.pickupNotifier!;
    try {
      return ProviderScope.containerOf(context, listen: false)
          .read(pickupDispatchProvider.notifier);
    } catch (_) {
      _fallbackPickupNotifier ??=
          PickupDispatchNotifier(audioService: widget.audioService);
      return _fallbackPickupNotifier!;
    }
  }

  @override
  void initState() {
    super.initState();
    _activeLocale = widget.initialLocale;
    widget.audioService.setLocale(_activeLocale);

    _initCollectorId();
    _initOperatingDistrict();
    if (widget.db != null) {
      _db = widget.db!;
      _ownsDb = false;
    } else if (widget.lotRepository != null) {
      _db = widget.lotRepository!.db;
      _ownsDb = false;
    } else {
      _db = AppDatabase();
      _ownsDb = true;
    }
    _ledgerRepo = widget.ledgerRepository ?? LedgerRepository(_db);
    _priceRepo = widget.priceRepository ?? PriceRepository(_db);

    _initConnectivityAndPending();

    if (!_isTestEnv) {
      _loadHandledPickups().then((_) {
        if (!mounted) return;
        try {
          _syncEngine =
              SyncEngine(db: _db, serverBaseUrl: AppConfig.apiBaseUrl);
          _syncSub = _syncEngine!.stateStream.listen((state) {
            if (!mounted) return;
            setState(() {
              _isOnline = state.isOnline;
              _pendingCount = state.pendingQueueCount;
            });
            unawaited(_checkPendingSettlementDialogs());
          });
        } catch (e) {
          debugPrint('[MainNavigationShell] SyncEngine init fallback: $e');
        }
        _initRealtimePickupSubscription();
        _initRealtimeSettlementSubscription();
        _startPickupPolling();
      });
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(widget.audioService.speakPrompt(_tabPromptKeys[_currentIndex]));
    });
  }

  Future<void> _loadHandledPickups() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getStringList(_handledPickupsPrefsKey) ?? const [];
      _handledPickupIds.addAll(saved);
    } catch (_) {}
  }

  Future<void> _markPickupHandled(PickupRequestDto pickup) async {
    _handledPickupIds.add(pickup.id);
    if (pickup.publicCode.isNotEmpty) {
      _handledPickupIds.add(pickup.publicCode);
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        _handledPickupsPrefsKey,
        _handledPickupIds.toList(),
      );
    } catch (_) {}
  }

  bool _isPickupHandled(PickupRequestDto pickup) {
    return _handledPickupIds.contains(pickup.id) ||
        (pickup.publicCode.isNotEmpty &&
            _handledPickupIds.contains(pickup.publicCode));
  }

  @override
  void didUpdateWidget(MainNavigationShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialLocale != oldWidget.initialLocale &&
        widget.initialLocale != _activeLocale) {
      setState(() {
        _activeLocale = widget.initialLocale;
      });
      widget.audioService.setLocale(widget.initialLocale);
    }
  }

  void _startPickupPolling() {
    _pickupPollTimer?.cancel();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_pollForNewPickups());
      unawaited(_checkPendingSettlementDialogs());
    });
    _pickupPollTimer = Timer.periodic(
      const Duration(seconds: 12),
      (_) {
        unawaited(_pollForNewPickups());
        if (_syncEngine != null) {
          unawaited(_syncEngine!.triggerSync());
        }
      },
    );
  }

  Future<void> _pollForNewPickups() async {
    if (!mounted || _isTestEnv) return;
    try {
      final notifier = _resolvePickupNotifier();
      final loc = await const LocationService().getCurrentOrFallbackLocation();
      final queryLat = loc.latitude != 0.0 ? loc.latitude : 19.0760;
      final queryLng = loc.longitude != 0.0 ? loc.longitude : 72.8777;
      final nearby = await notifier.fetchNearbyPickups(
        lat: queryLat,
        lng: queryLng,
        radiusMeters: 50000.0,
        playAudioAlert: false,
      );

      // Pick first unhandled CREATED request (ignoring already accepted/declined IDs)
      PickupRequestDto? incoming;
      final candidate = notifier.currentState.latestNewPickup;
      if (candidate != null &&
          candidate.status == 'CREATED' &&
          !_isPickupHandled(candidate)) {
        incoming = candidate;
      } else {
        for (final item in nearby) {
          if (item.status == 'CREATED' && !_isPickupHandled(item)) {
            incoming = item;
            break;
          }
        }
      }

      if (incoming != null && mounted && !_isPickupDialogOpen) {
        await _markPickupHandled(incoming);
        unawaited(HapticService.heavyImpact());
        unawaited(
          widget.audioService.speak(
            _activeLocale == 'mr'
                ? 'नवीन घरपोच पिकअप विनंती आली आहे.'
                : (_activeLocale == 'hi'
                    ? 'नई डोरस्टेप पिकअप रिक्वेस्ट आई है।'
                    : 'New doorstep pickup request received.'),
            localeOverride: _activeLocale,
          ),
        );
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppTheme.greenGoEarn,
            duration: const Duration(seconds: 5),
            content: Text(
              _activeLocale == 'mr'
                  ? 'नवीन घरपोच पिकअप विनंती: ${incoming.addressText ?? incoming.publicCode}'
                  : (_activeLocale == 'hi'
                      ? 'नई डोरस्टेप पिकअप रिक्वेस्ट: ${incoming.addressText ?? incoming.publicCode}'
                      : 'New doorstep pickup: ${incoming.addressText ?? incoming.publicCode}'),
            ),
            action: SnackBarAction(
              label: 'VIEW',
              textColor: Colors.white,
              onPressed: () {
                if (mounted && !_isPickupDialogOpen) {
                  _showPickupAlertDialog(context, _activeLocale, incoming!);
                }
              },
            ),
          ),
        );
        await _showPickupAlertDialog(context, _activeLocale, incoming);
      }
    } catch (e) {
      debugPrint('[MainNavigationShell] _pollForNewPickups error: $e');
    }
  }

  /// Checks local Drift DB (updated by SyncEngine pull) for any lot where the
  /// Authorized Recycler has confirmed handover but the Collector has not yet
  /// double-confirmed payment receipt.
  Future<void> _checkPendingSettlementDialogs() async {
    if (!mounted || _isTestEnv || _isSettlementDialogOpen) return;
    try {
      final lots = await _db.select(_db.localTransactions).get();
      for (final lot in lots) {
        if (lot.recyclerConfirmed &&
            !lot.collectorConfirmed &&
            !_promptedSettlementLotIds.contains(lot.lotId)) {
          final amount = lot.finalPrice ?? lot.quotedPrice;
          await _showSettlementConfirmDialog(
            lot.lotId,
            amount,
            lot.paymentStatus,
          );
          break;
        }
      }
    } catch (e) {
      debugPrint(
          '[MainNavigationShell] _checkPendingSettlementDialogs error: $e');
    }
  }

  void _initRealtimeSettlementSubscription() {
    if (!AppConfig.isSupabaseConfigured) return;
    try {
      final client = Supabase.instance.client;
      _txRealtimeChannel = client
          .channel('mobile-tx-settlements')
          .onPostgresChanges(
            event: PostgresChangeEvent.update,
            schema: 'public',
            table: 'transactions',
            callback: (payload) {
              if (!mounted || payload.newRecord.isEmpty) return;
              final rec = payload.newRecord;
              final lotId = rec['lot_id']?.toString();
              final recyclerConf = rec['recycler_confirmed'] == true;
              final collectorConf = rec['collector_confirmed'] == true;
              if (lotId != null &&
                  recyclerConf &&
                  !collectorConf &&
                  !_isSettlementDialogOpen &&
                  !_promptedSettlementLotIds.contains(lotId)) {
                final amount = (rec['final_price'] as num?)?.toDouble() ??
                    (rec['quoted_price'] as num?)?.toDouble() ??
                    0.0;
                final payMode =
                    rec['payment_status']?.toString() ?? 'cash_received';
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted && !_isSettlementDialogOpen) {
                    _showSettlementConfirmDialog(lotId, amount, payMode);
                  }
                });
              }
            },
          )
          .subscribe();
    } catch (e) {
      debugPrint('[MainNavigationShell] Realtime tx subscription skipped: $e');
    }
  }

  Future<void> _showSettlementConfirmDialog(
    String lotId,
    double amount,
    String paymentMode,
  ) async {
    _isSettlementDialogOpen = true;
    _promptedSettlementLotIds.add(lotId);
    unawaited(HapticService.heavyImpact());
    unawaited(
      widget.audioService.speak(
        _activeLocale == 'mr'
            ? 'रीसायकलरने हस्तांतरण तपासले आहे. ₹${amount.toStringAsFixed(0)} मिळाल्याची पुष्टी करा.'
            : (_activeLocale == 'hi'
                ? 'रीसायकलर ने हस्तांतरण सत्यापित किया है। ₹${amount.toStringAsFixed(0)} प्राप्त की पुष्टि करें।'
                : 'Handover verified by recycler. Confirm receipt of ₹${amount.toStringAsFixed(0)}.'),
        localeOverride: _activeLocale,
      ),
    );
    try {
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          title: Text(
            _activeLocale == 'mr'
                ? 'हस्तांतरण व पेमेंट पुष्टी'
                : (_activeLocale == 'hi'
                    ? 'हस्तांतरण और भुगतान पुष्टि'
                    : 'Handover & Payment Verification'),
            style: const TextStyle(fontWeight: FontWeight.w900),
          ),
          content: Text(
            'Lot: $lotId\nAmount: ₹${amount.toStringAsFixed(0)} ($paymentMode)\n\n'
            '${_activeLocale == 'mr' ? 'रीसायकलरने माल स्वीकारला आहे. पैसे मिळाले असल्यास खालील बटण दाबा.' : (_activeLocale == 'hi' ? 'रीसायकलर ने लॉट सत्यापित किया है। भुगतान मिलने पर पुष्टि करें।' : 'The recycler has verified this handover. Confirm once payment is received.')}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Later'),
            ),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.greenGoEarn,
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                await OfflineHandoverService(_db)
                    .collectorConfirmSettlement(lotId);
                if (_syncEngine != null) {
                  unawaited(_syncEngine!.triggerSync());
                }
                if (ctx.mounted) Navigator.pop(ctx);
              },
              icon: const Icon(Icons.verified_rounded),
              label: Text(
                _activeLocale == 'mr'
                    ? 'हस्तांतरण व पैसे मिळाले'
                    : (_activeLocale == 'hi'
                        ? 'हस्तांतरण और भुगतान की पुष्टि करें'
                        : 'Confirm Handover & Payment Received'),
              ),
            ),
          ],
        ),
      );
    } finally {
      _isSettlementDialogOpen = false;
    }
  }

  void _initRealtimePickupSubscription() {
    if (!AppConfig.isSupabaseConfigured) return;
    try {
      final client = Supabase.instance.client;
      _pickupRealtimeChannel = client
          .channel('mobile-pickup-requests')
          .onPostgresChanges(
            event: PostgresChangeEvent.insert,
            schema: 'public',
            table: 'pickup_requests',
            callback: (payload) {
              if (!mounted || payload.newRecord.isEmpty) return;
              final notifier = _resolvePickupNotifier();
              final incoming = notifier.ingestRealtimeRecord(payload.newRecord);
              if (incoming != null &&
                  incoming.status == 'CREATED' &&
                  !_isPickupHandled(incoming) &&
                  !_isPickupDialogOpen) {
                unawaited(_markPickupHandled(incoming));
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted && !_isPickupDialogOpen) {
                    _showPickupAlertDialog(context, _activeLocale, incoming);
                  }
                });
              }
            },
          )
          .subscribe();
    } catch (e) {
      debugPrint(
          '[MainNavigationShell] Realtime pickup subscription skipped: $e');
    }
  }

  Future<void> _initOperatingDistrict() async {
    try {
      final savedArea = await SessionService.getOperatingArea();
      if (savedArea != null && savedArea.isNotEmpty && mounted) {
        setState(() => _operatingDistrict = savedArea);
        return;
      }
      if (!_isTestEnv) {
        final loc =
            await const LocationService().getCurrentOrFallbackLocation();
        if (loc.source != 'pending' && loc.district.isNotEmpty && mounted) {
          setState(() => _operatingDistrict = loc.district);
        }
      }
    } catch (_) {}
  }

  Future<void> _handleLocaleChange(String newLocale) async {
    if (newLocale == _activeLocale) return;
    unawaited(HapticService.selectionClick());
    setState(() {
      _activeLocale = newLocale;
    });
    widget.audioService.setLocale(newLocale);
    await SessionService.setPreferredLocale(newLocale);

    try {
      final rows = await _db.select(_db.collectorProfile).get();
      if (rows.isNotEmpty) {
        await (_db.update(_db.collectorProfile)
              ..where((p) => p.collectorId.equals(rows.first.collectorId)))
            .write(
                CollectorProfileCompanion(preferredLanguage: Value(newLocale)));
      }
    } catch (_) {}

    widget.onLocaleChanged?.call(newLocale);
    if (!mounted) return;
    try {
      ProviderScope.containerOf(context, listen: false)
          .read(appLocaleProvider.notifier)
          .state = Locale(newLocale);
    } catch (_) {}
  }

  Future<void> _initConnectivityAndPending() async {
    try {
      final connectivityResult = await Connectivity().checkConnectivity();
      final hasConn = connectivityResult != ConnectivityResult.none;
      final count = countAll();
      final query = _db.selectOnly(_db.syncQueueEntries)
        ..addColumns([count])
        ..where(_db.syncQueueEntries.status.equals('pending'));
      final pending =
          (await query.map((row) => row.read(count)).getSingle()) ?? 0;
      if (mounted) {
        setState(() {
          _isOnline = hasConn;
          _pendingCount = pending;
        });
      }
    } catch (e) {
      debugPrint('[MainNavigationShell] _initConnectivityAndPending error: $e');
    }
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
    _syncSub?.cancel();
    _pickupPollTimer?.cancel();
    _pickupRealtimeChannel?.unsubscribe();
    _txRealtimeChannel?.unsubscribe();
    _syncEngine?.dispose();
    _fallbackPickupNotifier?.dispose();
    if (_ownsDb) {
      _db.close();
    }
    super.dispose();
  }

  void _onTabSelected(int index) {
    if (index == _currentIndex) return;
    HapticService.selectionClick();
    setState(() {
      _currentIndex = index;
    });
    unawaited(widget.audioService.speakPrompt(_tabPromptKeys[index]));
  }

  String get _appBarTitle {
    final locale = _activeLocale;
    switch (_currentIndex) {
      case 0:
        return locale == 'mr'
            ? 'माल जोडा'
            : (locale == 'hi' ? 'माल जोड़ें' : 'Add Lot');
      case 1:
        return locale == 'mr'
            ? 'आजचे दर फलक'
            : (locale == 'hi' ? 'आज का भाव' : 'Price Board');
      case 2:
        return locale == 'mr'
            ? 'माझी कमाई'
            : (locale == 'hi' ? 'मेरी कमाई' : 'Earnings & Lots');
      case 3:
        return locale == 'mr'
            ? 'सुरक्षा नियम'
            : (locale == 'hi' ? 'सुरक्षा नियम' : 'Safety Guidance');
      case 4:
        return locale == 'mr'
            ? 'माझे प्रोफाइल'
            : (locale == 'hi' ? 'मेरी प्रोफ़ाइल' : 'Profile');
      default:
        return locale == 'en' ? 'Kabadiwala Connect' : 'कबाडीवाला कनेक्ट';
    }
  }

  @override
  Widget build(BuildContext context) {
    final locale = _activeLocale;
    final isMr = locale == 'mr';
    final isHi = locale == 'hi';

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        if (_currentIndex != 0) {
          setState(() {
            _currentIndex = 0;
          });
          return;
        }

        final exitTitle = isMr
            ? 'अ‍ॅपमधून बाहेर पडायचे आहे का?'
            : (isHi ? 'ऐप बंद करें?' : 'Exit App?');
        final exitContent = isMr
            ? 'आपण कबाडीवाला कनेक्ट अ‍ॅपमधून बाहेर पडू इच्छिता?'
            : (isHi
                ? 'क्या आप कबाडीवाला कनेक्ट से बाहर निकलना चाहते हैं?'
                : 'Are you sure you want to exit Kabadiwala Connect?');
        final cancelText =
            isMr ? 'नाही (रद्द करा)' : (isHi ? 'नहीं, चालू रखें' : 'Cancel');
        final confirmText =
            isMr ? 'होय, बाहेर पडा' : (isHi ? 'हां, बाहर निकलें' : 'Exit');

        final shouldExit = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: Row(
              children: [
                const Icon(Icons.exit_to_app_rounded,
                    color: AppTheme.dangerRed, size: 28),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    exitTitle,
                    style: const TextStyle(
                        fontWeight: FontWeight.w900, fontSize: 18),
                  ),
                ),
              ],
            ),
            content: Text(
              exitContent,
              style: const TextStyle(fontSize: 14),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(cancelText,
                    style: const TextStyle(fontWeight: FontWeight.bold)),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.dangerRed),
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(confirmText,
                    style: const TextStyle(
                        color: Colors.white, fontWeight: FontWeight.bold)),
              ),
            ],
          ),
        );
        if (shouldExit == true && context.mounted) {
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            _appBarTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w900),
          ),
          actions: [
            PopupMenuButton<String>(
              key: const Key('shell_language_switcher'),
              tooltip: 'Switch Language',
              onSelected: _handleLocaleChange,
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'mr', child: Text('मराठी (Marathi)')),
                PopupMenuItem(value: 'hi', child: Text('हिंदी (Hindi)')),
                PopupMenuItem(value: 'en', child: Text('English')),
              ],
              child: Container(
                margin: const EdgeInsets.symmetric(vertical: 10),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: AppTheme.greenGoEarnLight,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                      color: AppTheme.greenGoEarn.withValues(alpha: 0.4)),
                ),
                child: Text(
                  locale == 'mr' ? 'मरा' : (locale == 'hi' ? 'हिं' : 'EN'),
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w900,
                    color: AppTheme.greenGoEarn,
                  ),
                ),
              ),
            ),
            IconButton(
              key: const Key('btn_doorstep_pickups'),
              tooltip: isMr
                  ? 'घरपोच पिकअप विनंत्या'
                  : (isHi ? 'घर से पिकअप' : 'Doorstep Pickups'),
              icon: const Icon(Icons.two_wheeler_rounded,
                  color: AppTheme.greenGoEarn, size: 24),
              onPressed: () {
                if (context.mounted) {
                  _checkDoorstepPickups(context, locale);
                }
              },
            ),
            IconButton(
              key: const Key('btn_open_privacy_screen'),
              tooltip: isMr
                  ? 'गोपनीयता व सुरक्षा'
                  : (isHi ? 'गोपनीयता एवं सुरक्षा' : 'Privacy & Security'),
              icon: const Icon(Icons.privacy_tip_outlined,
                  color: AppTheme.greenGoEarn, size: 24),
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => PrivacyScreen(
                      audioService: widget.audioService,
                      db: _db,
                      locale: locale,
                    ),
                  ),
                );
              },
            ),
            SpeakerButton(
              promptKey: _tabPromptKeys[_currentIndex],
              audioService: widget.audioService,
              tooltip: isMr
                  ? 'या स्क्रीनबद्दल माहिती ऐका'
                  : (isHi
                      ? 'इस स्क्रीन के बारे में सुनें'
                      : 'Listen Screen Info'),
            ),
            const SizedBox(width: 4),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              DemoBannerWidget(locale: locale),
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
                child: SyncStatusBadge(
                  isOnline: _isOnline,
                  pendingCount: _pendingCount,
                  locale: locale,
                  audioService: widget.audioService,
                  onTapSync: () async {
                    setState(() {
                      _isOnline = true;
                    });
                    unawaited(HapticService.mediumImpact());
                    try {
                      if (_syncEngine != null) {
                        await _syncEngine!.triggerSync();
                        await _checkPendingSettlementDialogs();
                      } else {
                        await _priceRepo.fetchLatestPricesFromServer();
                      }
                    } catch (_) {}
                  },
                ),
              ),
              Expanded(
                child: IndexedStack(
                  index: _currentIndex,
                  children: [
                    _buildAddLotTab(context, locale),
                    _buildPriceBoardTab(context, locale),
                    _buildEarningsTab(context, locale),
                    _buildSafetyTab(context, locale),
                    _buildProfileTab(context, locale),
                  ],
                ),
              ),
            ],
          ),
        ),
        bottomNavigationBar: Container(
          decoration: const BoxDecoration(
            border: Border(
                top: BorderSide(color: AppTheme.borderColor, width: 1.5)),
          ),
          child: BottomNavigationBar(
            currentIndex: _currentIndex,
            onTap: _onTabSelected,
            items: [
              BottomNavigationBarItem(
                icon: const Icon(Icons.add_box_rounded,
                    size: 28, key: Key('nav_add_lot')),
                activeIcon: const Icon(Icons.add_box,
                    size: 30, key: Key('nav_add_lot')),
                label: isMr ? 'माल जोडा' : (isHi ? 'माल जोड़ें' : 'Add Lot'),
              ),
              BottomNavigationBarItem(
                icon: const Icon(Icons.currency_rupee_rounded,
                    size: 28, key: Key('nav_price_board')),
                activeIcon: const Icon(Icons.monetization_on,
                    size: 30, key: Key('nav_price_board')),
                label: isMr ? 'दर फलक' : (isHi ? 'भाव सूची' : 'Price Board'),
              ),
              BottomNavigationBarItem(
                icon: const Icon(Icons.account_balance_wallet_outlined,
                    size: 28, key: Key('nav_earnings')),
                activeIcon: const Icon(Icons.account_balance_wallet,
                    size: 30, key: Key('nav_earnings')),
                label: isMr ? 'कमाई' : (isHi ? 'कमाई' : 'Earnings'),
              ),
              BottomNavigationBarItem(
                icon: const Icon(Icons.shield_outlined,
                    size: 28, key: Key('nav_safety')),
                activeIcon:
                    const Icon(Icons.shield, size: 30, key: Key('nav_safety')),
                label: isMr ? 'सुरक्षा' : (isHi ? 'सुरक्षा' : 'Safety'),
              ),
              BottomNavigationBarItem(
                icon: const Icon(Icons.person_outline_rounded,
                    size: 28, key: Key('nav_profile')),
                activeIcon: const Icon(Icons.person_rounded,
                    size: 30, key: Key('nav_profile')),
                label: isMr ? 'प्रोफाइल' : (isHi ? 'प्रोफ़ाइल' : 'Profile'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAddLotTab(BuildContext context, String locale) {
    return AddLotScreen(
      audioService: widget.audioService,
      lotRepository: widget.lotRepository ?? LotRepository(_db),
      priceRepository: _priceRepo,
      collectorId: _activeCollectorId,
      locale: locale,
      showAppBar: false,
    );
  }

  Widget _buildPriceBoardTab(BuildContext context, String locale) {
    return PriceBoardScreen(
      audioService: widget.audioService,
      priceRepository: _priceRepo,
      district: _operatingDistrict,
      locale: locale,
      enableLiveStream: !_isTestEnv,
      showAppBar: false,
    );
  }

  Widget _buildEarningsTab(BuildContext context, String locale) {
    return EarningsScreen(
      db: _db,
      audioService: widget.audioService,
      ledgerRepository: _ledgerRepo,
      collectorId: _activeCollectorId,
      locale: locale,
      showAppBar: false,
    );
  }

  Widget _buildSafetyTab(BuildContext context, String locale) {
    return SafetyScreen(
      locale: locale,
      showAppBar: false,
    );
  }

  Widget _buildProfileTab(BuildContext context, String locale) {
    return ProfileScreen(
      db: _db,
      audioService: widget.audioService,
      locale: locale,
      onLocaleChanged: _handleLocaleChange,
      showAppBar: false,
    );
  }

  Future<void> _checkDoorstepPickups(
      BuildContext context, String locale) async {
    final notifier = _resolvePickupNotifier();

    final loc = await const LocationService().getCurrentOrFallbackLocation();
    final queryLat = loc.latitude != 0.0 ? loc.latitude : 19.0760;
    final queryLng = loc.longitude != 0.0 ? loc.longitude : 72.8777;

    final nearby = await notifier.fetchNearbyPickups(
      lat: queryLat,
      lng: queryLng,
      radiusMeters: 50000.0,
      playAudioAlert: false,
    );

    if (!mounted || !context.mounted) return;

    // Prefer active accepted pickup first, then first unhandled CREATED pickup
    PickupRequestDto? target = notifier.currentState.activePickup;
    if (target == null) {
      for (final item in nearby) {
        if (!_isPickupHandled(item)) {
          target = item;
          break;
        }
      }
      target ??= nearby.isNotEmpty ? nearby.first : null;
    }

    if (target == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            locale == 'mr'
                ? 'सध्या जवळपास नवीन घरपोच पिकअप विनंत्या नाहीत.'
                : (locale == 'hi'
                    ? 'अभी आसपास कोई नई पिकअप रिक्वेस्ट नहीं है।'
                    : 'No nearby doorstep pickup requests right now.'),
          ),
          backgroundColor: AppTheme.textHighContrast,
          duration: const Duration(seconds: 3),
        ),
      );
      return;
    }

    await _showPickupAlertDialog(context, locale, target);
  }

  Future<void> _showPickupAlertDialog(
    BuildContext context,
    String locale,
    PickupRequestDto initialPickup,
  ) async {
    final notifier = _resolvePickupNotifier();
    _isPickupDialogOpen = true;
    var dialogPickup = initialPickup;

    try {
      await showDialog(
        context: context,
        builder: (dialogCtx) => StatefulBuilder(
          builder: (ctx, setDialogState) {
            return PickupAlertDialog(
              pickup: dialogPickup,
              audioService: widget.audioService,
              locale: locale,
              onAccept: () async {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).hideCurrentSnackBar();
                }
                await _markPickupHandled(dialogPickup);
                await notifier.acceptPickup(dialogPickup);
                setDialogState(() {
                  dialogPickup = notifier.currentState.activePickup ??
                      PickupRequestDto(
                        id: dialogPickup.id,
                        publicCode: dialogPickup.publicCode,
                        status: 'ACCEPTED',
                        categories: dialogPickup.categories,
                        photoUrls: dialogPickup.photoUrls,
                        addressText: dialogPickup.addressText,
                        latitude: dialogPickup.latitude,
                        longitude: dialogPickup.longitude,
                        estimatedDistanceKm: dialogPickup.estimatedDistanceKm,
                        assignedCollectorId: _activeCollectorId,
                        citizenPhone: dialogPickup.citizenPhone,
                        customerName: dialogPickup.customerName,
                        weightCategory: dialogPickup.weightCategory,
                        preferredTimeSlot: dialogPickup.preferredTimeSlot,
                        createdAt: dialogPickup.createdAt,
                      );
                });
              },
              onDecline: () async {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).hideCurrentSnackBar();
                }
                await _markPickupHandled(dialogPickup);
                await notifier.declinePickup(dialogPickup);
                if (dialogCtx.mounted) Navigator.pop(dialogCtx);
                unawaited(widget.audioService.speak(
                  locale == 'mr'
                      ? 'पिकअप नाकारले आहे.'
                      : (locale == 'hi'
                          ? 'पिकअप अस्वीकार किया गया।'
                          : 'Pickup declined.'),
                  localeOverride: locale,
                ));
              },
              onArrived: () async {
                final messenger = ScaffoldMessenger.of(context);
                await _markPickupHandled(dialogPickup);
                await notifier.markArrived(dialogPickup.id);
                await notifier.completePickup(dialogPickup.id);

                final primaryCat = dialogPickup.categories.isNotEmpty
                    ? dialogPickup.categories.first
                    : 'PCB';
                await _db.into(_db.collectedPickups).insertOnConflictUpdate(
                      CollectedPickupsCompanion.insert(
                        id: dialogPickup.id.isNotEmpty
                            ? dialogPickup.id
                            : dialogPickup.publicCode,
                        publicCode: dialogPickup.publicCode,
                        collectorId: _activeCollectorId,
                        customerName: Value(dialogPickup.customerName),
                        citizenPhone: Value(dialogPickup.citizenPhone),
                        addressText: Value(dialogPickup.addressText),
                        latitude: dialogPickup.latitude,
                        longitude: dialogPickup.longitude,
                        photoUrlsJson: jsonEncode(dialogPickup.photoUrls),
                        categoriesJson: jsonEncode(dialogPickup.categories),
                        primaryCategory: primaryCat,
                        weightCategory: Value(dialogPickup.weightCategory),
                        notes: Value(dialogPickup.notes),
                        status: const Value('in_possession'),
                        collectedAt: DateTime.now(),
                      ),
                    );

                if (dialogCtx.mounted) Navigator.pop(dialogCtx);
                if (!mounted) return;
                messenger.showSnackBar(
                  SnackBar(
                    backgroundColor: AppTheme.greenGoEarn,
                    duration: const Duration(seconds: 4),
                    content: Text(
                      locale == 'mr'
                          ? 'संकलित माल Saved Lots (ताब्यात) मध्ये जतन केला आहे!'
                          : (locale == 'hi'
                              ? 'एकत्रित माल Saved Lots (कब्जे में) में सहेजा गया!'
                              : 'Collected scrap saved to Saved Lots (In Possession)!'),
                    ),
                  ),
                );
              },
            );
          },
        ),
      );
    } finally {
      _isPickupDialogOpen = false;
    }
  }
}
