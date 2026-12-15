import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/audio/audio_service.dart';
import '../../core/hardware/navigation_service.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models/pickup_request_model.dart';
import 'speaker_button.dart';

/// Low-literacy modal dialog alerting collector of a nearby citizen pickup request.
/// Features 56dp+ touch targets, big pictorial category cues, and spoken audio prompt.
class PickupAlertDialog extends StatelessWidget {
  final PickupRequestDto pickup;
  final AudioFeedbackService audioService;
  final NavigationService? navigationService;
  final VoidCallback onAccept;
  final VoidCallback onDecline;
  final VoidCallback? onArrived;
  final String locale;

  const PickupAlertDialog({
    super.key,
    required this.pickup,
    required this.audioService,
    this.navigationService,
    required this.onAccept,
    required this.onDecline,
    this.onArrived,
    this.locale = 'mr',
  });

  String _getSpokenPrompt() {
    final dist = (pickup.estimatedDistanceKm ?? 1.5).toStringAsFixed(1);
    final cats = pickup.categories.join(', ');
    if (locale == 'hi') {
      return 'नया पिकअप उपलब्ध है — $dist किलोमीटर दूर, $cats.';
    } else if (locale == 'en') {
      return 'New pickup request available — $dist km away, $cats.';
    }
    return 'नवीन पिकअप विनंती उपलब्ध आहे — $dist किलोमीटर दूर, $cats.';
  }

  Future<void> _openGoogleMaps(BuildContext context) async {
    final nav = navigationService ?? NavigationService();
    final hasValidCoords =
        pickup.latitude.abs() >= 0.001 || pickup.longitude.abs() >= 0.001;
    bool launched = await nav.launchTurnByTurnNavigation(
      latitude: pickup.latitude,
      longitude: pickup.longitude,
      addressText: pickup.addressText,
    );

    if (!launched) {
      // Fallback: open Google Maps directions URL directly in external browser/Maps app
      final destination = hasValidCoords
          ? '${pickup.latitude},${pickup.longitude}'
          : Uri.encodeComponent(pickup.addressText ?? 'Maharashtra, India');
      final webDirUri = Uri.parse(
        'https://www.google.com/maps/dir/?api=1&destination=$destination&travelmode=driving',
      );
      try {
        launched =
            await launchUrl(webDirUri, mode: LaunchMode.externalApplication);
      } catch (_) {
        launched = false;
      }
    }

    if (!launched && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            locale == 'mr'
                ? 'Google Maps उघडता आले नाही. कृपया इंटरनेट व Maps तपासा.'
                : (locale == 'hi'
                    ? 'Google Maps नहीं खुल सका। कृपया इंटरनेट और Maps जांचें।'
                    : 'Could not open Google Maps. Check internet connection or Maps app.'),
          ),
          backgroundColor: Colors.orange.shade800,
          duration: const Duration(seconds: 4),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAccepted =
        pickup.status == 'ACCEPTED' || pickup.status == 'ARRIVED';
    final distStr = (pickup.estimatedDistanceKm ?? 1.5).toStringAsFixed(1);

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      backgroundColor: Colors.white,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: AppTheme.greenGoEarn.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(Icons.location_on,
                              color: AppTheme.greenGoEarn, size: 24),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                isAccepted
                                    ? (locale == 'mr'
                                        ? 'सक्रिय पिकअप'
                                        : 'Active Pickup')
                                    : (locale == 'mr'
                                        ? 'नवीन पिकअप विनंती'
                                        : 'New Pickup Request'),
                                style: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                  color: AppTheme.textHighContrast,
                                ),
                              ),
                              Text(
                                pickup.publicCode,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontFamily: 'monospace',
                                  color: Colors.grey.shade600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  SpeakerButton(
                    audioService: audioService,
                    onPressed: () => audioService.speak(_getSpokenPrompt(),
                        localeOverride: locale),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (pickup.photoUrls.isNotEmpty) ...[
                SizedBox(
                  height: 132,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: pickup.photoUrls.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (context, index) {
                      final url = pickup.photoUrls[index];
                      return GestureDetector(
                        onTap: () {
                          showDialog(
                            context: context,
                            builder: (ctx) => Dialog(
                              backgroundColor: Colors.black,
                              insetPadding: const EdgeInsets.all(8),
                              child: Stack(
                                children: [
                                  Center(
                                    child: InteractiveViewer(
                                      child: Image.network(
                                        url,
                                        fit: BoxFit.contain,
                                        errorBuilder: (_, __, ___) =>
                                            const Icon(
                                          Icons.broken_image,
                                          color: Colors.white,
                                          size: 64,
                                        ),
                                      ),
                                    ),
                                  ),
                                  Positioned(
                                    top: 10,
                                    right: 10,
                                    child: IconButton(
                                      icon: const Icon(Icons.close,
                                          color: Colors.white, size: 28),
                                      onPressed: () => Navigator.of(ctx).pop(),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                        child: Container(
                          width: pickup.photoUrls.length == 1 ? 260 : 150,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            color: Colors.black12,
                            border: Border.all(color: Colors.grey.shade300),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              Image.network(
                                url,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => Center(
                                  child: Icon(Icons.inventory_2,
                                      color: Colors.grey.shade500, size: 40),
                                ),
                              ),
                              Positioned(
                                bottom: 6,
                                right: 6,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 7, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.65),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(Icons.zoom_in,
                                          color: Colors.white, size: 13),
                                      const SizedBox(width: 3),
                                      Text(
                                        pickup.photoUrls.length > 1
                                            ? '${index + 1}/${pickup.photoUrls.length}'
                                            : (locale == 'mr'
                                                ? 'मोठा करा'
                                                : (locale == 'hi'
                                                    ? 'बड़ा देखें'
                                                    : 'Zoom')),
                                        style: const TextStyle(
                                            color: Colors.white, fontSize: 10),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 12),
              ],
              if (pickup.weightCategory != null &&
                  pickup.weightCategory!.isNotEmpty) ...[
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: AppTheme.greenGoEarn.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                        color: AppTheme.greenGoEarn.withValues(alpha: 0.3)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.scale_rounded,
                          size: 18, color: AppTheme.greenGoEarn),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          locale == 'mr'
                              ? 'अंदाजे वजन श्रेणी: ${pickup.weightCategory}'
                              : (locale == 'hi'
                                  ? 'अनुमानित वजन श्रेणी: ${pickup.weightCategory}'
                                  : 'Est. Weight Category: ${pickup.weightCategory}'),
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.greenGoEarn,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],
              if (pickup.notes != null && pickup.notes!.trim().isNotEmpty) ...[
                Container(
                  key: const Key('pickup_alert_items_note'),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFF93C5FD)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.inventory_2_rounded,
                          size: 18, color: Color(0xFF1E40AF)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          locale == 'mr'
                              ? 'वस्तू: ${pickup.notes!.trim()}'
                              : (locale == 'hi'
                                  ? 'सामान: ${pickup.notes!.trim()}'
                                  : 'Items: ${pickup.notes!.trim()}'),
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF1E40AF),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],
              Row(
                children: [
                  Icon(Icons.person, size: 18, color: Colors.grey.shade700),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      (pickup.customerName != null &&
                              pickup.customerName!.trim().isNotEmpty)
                          ? pickup.customerName!.trim()
                          : (locale == 'mr'
                              ? 'नागरिक'
                              : (locale == 'hi' ? 'नागरिक' : 'Citizen')),
                      key: const Key('pickup_customer_name'),
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.textHighContrast,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.grey.shade100,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.grey.shade300),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: AppTheme.greenGoEarn,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '$distStr km',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            pickup.addressText ??
                                (locale == 'mr'
                                    ? 'जवळचे ठिकाण'
                                    : 'Nearby Location'),
                            style: const TextStyle(
                                fontSize: 13, color: AppTheme.textHighContrast),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (pickup.preferredTimeSlot != null) ...[
                            const SizedBox(height: 4),
                            Row(
                              children: [
                                Icon(Icons.schedule,
                                    size: 12, color: Colors.grey.shade600),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: Text(
                                    pickup.preferredTimeSlot!,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: Colors.grey.shade700,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              if (pickup.citizenPhone != null &&
                  pickup.citizenPhone!.isNotEmpty) ...[
                SizedBox(
                  height: 44,
                  child: OutlinedButton.icon(
                    key: const Key('btn_call_citizen'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.blue.shade800,
                      side: BorderSide(color: Colors.blue.shade300),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10)),
                    ),
                    onPressed: () async {
                      final cleanPhone = pickup.citizenPhone!
                          .replaceAll(RegExp(r'[^0-9+]'), '');
                      final telUri = Uri.parse('tel:$cleanPhone');
                      if (await canLaunchUrl(telUri)) {
                        await launchUrl(telUri);
                      }
                    },
                    icon: const Icon(Icons.phone, size: 18),
                    label: Text(
                      locale == 'mr'
                          ? 'नागरिकाला कॉल करा (${pickup.citizenPhone})'
                          : 'Call Citizen (${pickup.citizenPhone})',
                      style: const TextStyle(
                          fontSize: 13, fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              if (pickup.categories.isNotEmpty) ...[
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: pickup.categories.map((cat) {
                    return Chip(
                      backgroundColor:
                          AppTheme.greenGoEarn.withValues(alpha: 0.08),
                      side: BorderSide(
                          color: AppTheme.greenGoEarn.withValues(alpha: 0.3)),
                      label: Text(
                        cat,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.greenGoEarn,
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 14),
              ],
              if (!isAccepted) ...[
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 56,
                        child: OutlinedButton.icon(
                          key: const Key('btn_decline_pickup'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.red.shade700,
                            side: BorderSide(
                                color: Colors.red.shade300, width: 1.5),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14)),
                          ),
                          onPressed: onDecline,
                          icon: const Icon(Icons.close, size: 24),
                          label: Text(
                            locale == 'mr' ? 'नाकारा' : 'Decline',
                            style: const TextStyle(
                                fontSize: 15, fontWeight: FontWeight.bold),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: SizedBox(
                        height: 56,
                        child: ElevatedButton.icon(
                          key: const Key('btn_accept_pickup'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppTheme.greenGoEarn,
                            foregroundColor: Colors.white,
                            elevation: 2,
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14)),
                          ),
                          onPressed: onAccept,
                          icon: const Icon(Icons.check_circle, size: 24),
                          label: Text(
                            locale == 'mr'
                                ? 'स्वीकारा (Accept)'
                                : 'Accept Pickup',
                            style: const TextStyle(
                                fontSize: 15, fontWeight: FontWeight.bold),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ] else ...[
                SizedBox(
                  height: 56,
                  child: ElevatedButton.icon(
                    key: const Key('btn_start_navigation'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.blue.shade700,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14)),
                    ),
                    onPressed: () => _openGoogleMaps(context),
                    icon: const Icon(Icons.navigation, size: 24),
                    label: Text(
                      locale == 'mr'
                          ? 'नॅव्हिगेशन सुरू करा (Maps)'
                          : 'Start Navigation',
                      style: const TextStyle(
                          fontSize: 15, fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 56,
                  child: ElevatedButton.icon(
                    key: const Key('btn_arrived_destination'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.greenGoEarn,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14)),
                    ),
                    onPressed: onArrived,
                    icon: const Icon(Icons.inventory_2_rounded, size: 24),
                    label: Text(
                      locale == 'mr'
                          ? 'माल जतन करा / Save Lot'
                          : (locale == 'hi'
                              ? 'लॉट सहेजें / Save Lot'
                              : 'Save to My Collected Lots'),
                      style: const TextStyle(
                          fontSize: 15, fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
