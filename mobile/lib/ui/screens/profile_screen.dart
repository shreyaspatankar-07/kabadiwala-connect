import 'dart:async';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' as drift;
import 'package:flutter/material.dart';
import '../../core/audio/audio_service.dart';
import '../../core/auth/session_service.dart';
import '../../core/haptics/haptic_service.dart';
import '../../core/services/location_service.dart';
import '../../core/theme/app_theme.dart';
import '../../data/local_database.dart';
import '../widgets/speaker_button.dart';
import 'privacy_screen.dart';

/// Collector Profile, Operating Area, Language Switcher & Change-PIN Screen (TC-A01, TC-A02, TC-A03).
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({
    super.key,
    required this.db,
    required this.audioService,
    this.locale = 'mr',
    this.onLocaleChanged,
    this.showAppBar = true,
    this.locationService,
  });

  final AppDatabase db;
  final AudioFeedbackService audioService;
  final String locale;
  final ValueChanged<String>? onLocaleChanged;
  final bool showAppBar;
  final LocationService? locationService;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  static const List<String> _knownDistricts = [
    'Mumbai',
    'Thane',
    'Palghar',
    'Pune',
    'Nashik',
    'Nagpur',
    'Amravati',
    'Chhatrapati Sambhajinagar',
    'Kolhapur',
    'Solapur',
  ];

  String _collectorId = 'KC-C-...';
  String _operatingDistrict = 'Detecting GPS...';
  bool _isDetectingGps = false;

  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();

  // Change PIN controllers
  final TextEditingController _currentPinController = TextEditingController();
  final TextEditingController _newPinController = TextEditingController();
  final TextEditingController _confirmPinController = TextEditingController();
  bool _isSavingPin = false;
  String? _pinError;
  String? _pinSuccess;

  @override
  void initState() {
    super.initState();
    _loadProfileData();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _currentPinController.dispose();
    _newPinController.dispose();
    _confirmPinController.dispose();
    super.dispose();
  }

  Future<void> _loadProfileData() async {
    final id = await SessionService.getOrCreateCollectorId();
    final savedArea = await SessionService.getOperatingArea();
    final savedName = await SessionService.getDisplayName();
    final savedPhone = await SessionService.getPhone();

    String? dbArea;
    try {
      final rows = await widget.db.select(widget.db.collectorProfile).get();
      if (rows.isNotEmpty) {
        dbArea = rows.first.operatingArea;
      }
    } catch (_) {}

    if (mounted) {
      setState(() {
        _collectorId = id;
        _nameController.text = savedName ?? '';
        _phoneController.text = savedPhone ?? '';
        if (savedArea != null && savedArea.isNotEmpty) {
          _operatingDistrict = savedArea;
        } else if (dbArea != null && dbArea.isNotEmpty && dbArea != 'Palghar') {
          _operatingDistrict = dbArea;
        } else {
          _operatingDistrict = dbArea ?? 'Detecting GPS...';
        }
      });
    }

    if (savedArea == null || savedArea.isEmpty) {
      await _detectOperatingDistrict(silent: true);
    }
  }

  Future<void> _detectOperatingDistrict({bool silent = false}) async {
    if (mounted) setState(() => _isDetectingGps = true);
    try {
      final svc = widget.locationService ?? const LocationService();
      final loc = await svc.getCurrentOrFallbackLocation();
      if (loc.source != 'pending' &&
          loc.district.isNotEmpty &&
          loc.district != 'Detecting GPS...') {
        await _persistOperatingDistrict(loc.district);
      } else if (!silent && mounted) {
        setState(() {
          if (_operatingDistrict == 'Detecting GPS...') {
            _operatingDistrict = 'Mumbai';
          }
        });
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _isDetectingGps = false);
    }
  }

  Future<void> _persistOperatingDistrict(String district) async {
    await SessionService.saveOperatingArea(district);
    try {
      final rows = await widget.db.select(widget.db.collectorProfile).get();
      if (rows.isNotEmpty) {
        await (widget.db.update(widget.db.collectorProfile)
              ..where((p) => p.collectorId.equals(rows.first.collectorId)))
            .write(CollectorProfileCompanion(operatingArea: drift.Value(district)));
      } else {
        await widget.db.into(widget.db.collectorProfile).insertOnConflictUpdate(
              CollectorProfileCompanion.insert(
                collectorId: _collectorId,
                operatingArea: district,
                createdAt: DateTime.now(),
              ),
            );
      }
    } catch (_) {}

    if (mounted) {
      setState(() => _operatingDistrict = district);
    }
  }

  Future<void> _saveContactDetails() async {
    await HapticService.selectionClick();
    await SessionService.saveDisplayName(_nameController.text.trim());
    await SessionService.savePhone(_phoneController.text.trim());

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            widget.locale == 'mr'
                ? 'प्रोफाइल माहिती जतन झाली!'
                : (widget.locale == 'hi' ? 'प्रोफ़ाइल जानकारी सहेजी गई!' : 'Profile details saved!'),
          ),
          backgroundColor: AppTheme.greenGoEarn,
        ),
      );
    }
  }

  Future<void> _switchLanguage(String newLocale) async {
    await HapticService.selectionClick();
    await SessionService.setPreferredLocale(newLocale);
    widget.audioService.setLocale(newLocale);
    try {
      await (widget.db.update(widget.db.collectorProfile)
            ..where((p) => p.collectorId.equals(_collectorId)))
          .write(CollectorProfileCompanion(preferredLanguage: drift.Value(newLocale)));
    } catch (_) {}

    widget.onLocaleChanged?.call(newLocale);
  }

  Future<void> _handleChangePin() async {
    final currentPin = _currentPinController.text.trim();
    final newPin = _newPinController.text.trim();
    final confirmPin = _confirmPinController.text.trim();

    setState(() {
      _pinError = null;
      _pinSuccess = null;
    });

    if (currentPin.length != 4 || !RegExp(r'^\d{4}$').hasMatch(currentPin)) {
      setState(() {
        _pinError = widget.locale == 'mr'
            ? 'कृपया सध्याचा ४-अंकी पिन टाका.'
            : (widget.locale == 'hi'
                ? 'कृपया वर्तमान ४-अंकों का पिन दर्ज करें।'
                : 'Please enter your valid 4-digit current PIN.');
      });
      return;
    }

    if (newPin.length != 4 || !RegExp(r'^\d{4}$').hasMatch(newPin)) {
      setState(() {
        _pinError = widget.locale == 'mr'
            ? 'नवीन पिन ४ अंकी असणे आवश्यक आहे.'
            : (widget.locale == 'hi'
                ? 'नया पिन ४ अंकों का होना चाहिए।'
                : 'New PIN must be exactly 4 digits.');
      });
      return;
    }

    if (newPin != confirmPin) {
      setState(() {
        _pinError = widget.locale == 'mr'
            ? 'नवीन पिन आणि पुष्टी पिन जुळत नाहीत.'
            : (widget.locale == 'hi'
                ? 'नया पिन और पुष्टि पिन मेल नहीं खाते।'
                : 'New PIN and confirmation PIN do not match.');
      });
      return;
    }

    setState(() => _isSavingPin = true);

    try {
      final currentHash = sha256.convert(utf8.encode(currentPin)).toString();
      bool currentVerified = await SessionService.verifyPin(currentHash);

      if (!currentVerified) {
        final rows = await widget.db.select(widget.db.collectorProfile).get();
        if (rows.isNotEmpty) {
          final storedHash = rows.first.quickPinHash;
          if (storedHash != null && storedHash.isNotEmpty && storedHash == currentHash) {
            currentVerified = true;
          }
        }
      }

      if (!currentVerified) {
        await HapticService.errorAlert();
        if (mounted) {
          setState(() {
            _isSavingPin = false;
            _pinError = widget.locale == 'mr'
                ? 'सध्याचा पिन चुकीचा आहे!'
                : (widget.locale == 'hi'
                    ? 'वर्तमान पिन गलत है!'
                    : 'Current PIN is incorrect.');
          });
        }
        return;
      }

      final newHash = sha256.convert(utf8.encode(newPin)).toString();
      await SessionService.savePinHash(newHash);

      final rows = await widget.db.select(widget.db.collectorProfile).get();
      if (rows.isNotEmpty) {
        await (widget.db.update(widget.db.collectorProfile)
              ..where((p) => p.collectorId.equals(rows.first.collectorId)))
            .write(CollectorProfileCompanion(quickPinHash: drift.Value(newHash)));
      }

      await HapticService.heavyImpact();
      final msg = widget.locale == 'mr'
          ? 'पिन यशस्वीरित्या बदलला आहे!'
          : (widget.locale == 'hi' ? 'पिन सफलतापूर्वक बदल दिया गया!' : 'PIN updated successfully!');
      unawaited(widget.audioService.speakCustomText(msg));

      if (mounted) {
        setState(() {
          _isSavingPin = false;
          _pinSuccess = msg;
          _currentPinController.clear();
          _newPinController.clear();
          _confirmPinController.clear();
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isSavingPin = false;
          _pinError = 'Error updating PIN: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final locale = widget.locale;
    final isMr = locale == 'mr';
    final isHi = locale == 'hi';

    final body = SingleChildScrollView(
      padding: const EdgeInsets.all(16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Collector ID Identity Card
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppTheme.borderColor, width: 1.5),
            ),
            child: Row(
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: AppTheme.greenGoEarnLight,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: const Icon(Icons.badge_rounded, color: AppTheme.greenGoEarn, size: 32),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isMr
                            ? 'कबाडीवाला ओळख क्रमांक'
                            : (isHi ? 'कबाड़ीवाला आईडी' : 'Collector ID'),
                        style: const TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w700, color: AppTheme.textMuted),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _collectorId,
                        key: const Key('profile_collector_id'),
                        style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                            fontFamily: 'monospace',
                            color: AppTheme.textHighContrast),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        isMr
                            ? 'आधार/कागदपत्रे आवश्यक नाहीत'
                            : (isHi ? 'आधार आवश्यक नहीं' : 'Zero-PII Verified Account'),
                        style: const TextStyle(
                            fontSize: 11, fontWeight: FontWeight.w700, color: AppTheme.greenGoEarn),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // 2. Reactive Language Switcher Card (TC-A02)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppTheme.borderColor, width: 1.5),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isMr ? 'भाषा बदला (Language)' : (isHi ? 'भाषा चुनें (Language)' : 'App Language'),
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    _buildLangChip('mr', 'मराठी', locale == 'mr'),
                    const SizedBox(width: 8),
                    _buildLangChip('hi', 'हिंदी', locale == 'hi'),
                    const SizedBox(width: 8),
                    _buildLangChip('en', 'English', locale == 'en'),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // 3. Operating District & Optional Profile Fields (TC-A03)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppTheme.borderColor, width: 1.5),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        isMr
                            ? 'कार्यक्षेत्र / जिल्हा'
                            : (isHi ? 'कार्य क्षेत्र / जिला' : 'Operating District / City'),
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
                      ),
                    ),
                    TextButton.icon(
                      key: const Key('profile_detect_gps_btn'),
                      onPressed: _isDetectingGps ? null : () => _detectOperatingDistrict(silent: false),
                      icon: _isDetectingGps
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.my_location_rounded, size: 18),
                      label: Text(isMr ? 'GPS तपासा' : (isHi ? 'GPS खोजें' : 'Detect GPS')),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                DropdownButtonFormField<String>(
                  key: const Key('profile_district_dropdown'),
                  initialValue: _knownDistricts.contains(_operatingDistrict)
                      ? _operatingDistrict
                      : null,
                  hint: Text(_operatingDistrict, style: const TextStyle(fontWeight: FontWeight.bold)),
                  decoration: InputDecoration(
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  ),
                  items: _knownDistricts
                      .map((d) => DropdownMenuItem(value: d, child: Text(d)))
                      .toList(),
                  onChanged: (val) {
                    if (val != null) _persistOperatingDistrict(val);
                  },
                ),
                const SizedBox(height: 14),
                TextField(
                  key: const Key('profile_name_input'),
                  controller: _nameController,
                  decoration: InputDecoration(
                    labelText: isMr
                        ? 'नाव / दुकान नाव (ऐच्छिक)'
                        : (isHi ? 'नाम / दुकान का नाम (वैकल्पिक)' : 'Name / Shop Name (Optional)'),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('profile_phone_input'),
                  controller: _phoneController,
                  keyboardType: TextInputType.phone,
                  decoration: InputDecoration(
                    labelText: isMr
                        ? 'फोन नंबर (ऐच्छिक)'
                        : (isHi ? 'फ़ोन नंबर (वैकल्पिक)' : 'Phone Number (Optional)'),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 56,
                  child: ElevatedButton.icon(
                    key: const Key('btn_save_profile_details'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.greenGoEarn,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: _saveContactDetails,
                    icon: const Icon(Icons.save_rounded),
                    label: Text(
                      isMr ? 'माहिती जतन करा' : (isHi ? 'जानकारी सहेजें' : 'Save Details'),
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // 4. Change PIN Card (TC-A01 — requires verifying current PIN)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppTheme.borderColor, width: 1.5),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  isMr
                      ? '४-अंकी पिन बदला (Change PIN)'
                      : (isHi ? '४-अंकों का पिन बदलें (Change PIN)' : 'Change 4-Digit Security PIN'),
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 10),
                TextField(
                  key: const Key('input_current_pin'),
                  controller: _currentPinController,
                  keyboardType: TextInputType.number,
                  maxLength: 4,
                  obscureText: true,
                  decoration: InputDecoration(
                    labelText: isMr
                        ? 'सध्याचा पिन'
                        : (isHi ? 'वर्तमान पिन' : 'Current 4-Digit PIN'),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  key: const Key('input_new_pin'),
                  controller: _newPinController,
                  keyboardType: TextInputType.number,
                  maxLength: 4,
                  obscureText: true,
                  decoration: InputDecoration(
                    labelText: isMr
                        ? 'नवीन ४-अंकी पिन'
                        : (isHi ? 'नया ४-अंकों का पिन' : 'New 4-Digit PIN'),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  key: const Key('input_confirm_pin'),
                  controller: _confirmPinController,
                  keyboardType: TextInputType.number,
                  maxLength: 4,
                  obscureText: true,
                  decoration: InputDecoration(
                    labelText: isMr
                        ? 'नवीन पिन पुन्हा टाका'
                        : (isHi ? 'नया पिन पुनः दर्ज करें' : 'Confirm New PIN'),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                if (_pinError != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _pinError!,
                    style: const TextStyle(
                        color: AppTheme.dangerRed, fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                ],
                if (_pinSuccess != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _pinSuccess!,
                    style: const TextStyle(
                        color: AppTheme.greenGoEarn, fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                ],
                const SizedBox(height: 12),
                SizedBox(
                  height: 56,
                  child: ElevatedButton.icon(
                    key: const Key('btn_change_pin'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.textHighContrast,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: _isSavingPin ? null : _handleChangePin,
                    icon: const Icon(Icons.lock_reset_rounded),
                    label: Text(
                      isMr ? 'पिन बदला' : (isHi ? 'पिन बदलें' : 'Update PIN'),
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // 5. Privacy & Security Screen shortcut
          SizedBox(
            height: 56,
            child: OutlinedButton.icon(
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => PrivacyScreen(
                      audioService: widget.audioService,
                      db: widget.db,
                      locale: locale,
                    ),
                  ),
                );
              },
              icon: const Icon(Icons.privacy_tip_outlined, color: AppTheme.greenGoEarn),
              label: Text(
                isMr
                    ? 'गोपनीयता व डेटा नियंत्रण'
                    : (isHi ? 'गोपनीयता एवं डेटा नियंत्रण' : 'Privacy & Data Controls'),
              ),
            ),
          ),
        ],
      ),
    );

    if (!widget.showAppBar) {
      return Container(color: AppTheme.backgroundLight, child: body);
    }

    return Scaffold(
      backgroundColor: AppTheme.backgroundLight,
      appBar: AppBar(
        title: Text(
          isMr ? 'माझे प्रोफाइल' : (isHi ? 'मेरी प्रोफ़ाइल' : 'My Profile'),
          style: const TextStyle(fontWeight: FontWeight.w900),
        ),
        actions: [
          SpeakerButton(
            audioService: widget.audioService,
            promptKey: 'tabSafety',
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(child: body),
    );
  }

  Widget _buildLangChip(String code, String label, bool isSelected) {
    return Expanded(
      child: InkWell(
        key: Key('profile_lang_$code'),
        borderRadius: BorderRadius.circular(12),
        onTap: () => _switchLanguage(code),
        child: Container(
          height: 56,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: isSelected ? AppTheme.greenGoEarn : AppTheme.backgroundLight,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isSelected ? AppTheme.greenGoEarn : AppTheme.borderColor,
              width: 1.5,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontWeight: FontWeight.w800,
              color: isSelected ? Colors.white : AppTheme.textHighContrast,
            ),
          ),
        ),
      ),
    );
  }
}
