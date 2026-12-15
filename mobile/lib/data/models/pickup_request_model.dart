/// Model representing a citizen doorstep pickup request on mobile.
class PickupRequestDto {
  final String id;
  final String publicCode;
  final String status;
  final List<String> categories;
  final List<String> photoUrls;
  final String? addressText;
  final double latitude;
  final double longitude;
  final double? estimatedDistanceKm;
  final String? assignedCollectorId;
  final String? citizenPhone;
  final String? customerName;
  final String? weightCategory;
  final String? preferredTimeSlot;

  /// Citizen's optional "What items are you selling?" note.
  final String? notes;
  final DateTime createdAt;

  const PickupRequestDto({
    required this.id,
    required this.publicCode,
    required this.status,
    required this.categories,
    required this.photoUrls,
    this.addressText,
    required this.latitude,
    required this.longitude,
    this.estimatedDistanceKm,
    this.assignedCollectorId,
    this.citizenPhone,
    this.customerName,
    this.weightCategory,
    this.preferredTimeSlot,
    this.notes,
    required this.createdAt,
  });

  static double? _toDouble(dynamic val) {
    if (val == null) return null;
    if (val is num) return val.toDouble();
    return double.tryParse(val.toString());
  }

  factory PickupRequestDto.fromJson(Map<String, dynamic> json) {
    return PickupRequestDto(
      id: json['id']?.toString() ?? '',
      publicCode: json['public_code']?.toString() ??
          json['publicCode']?.toString() ??
          '',
      status: json['status']?.toString() ?? 'CREATED',
      categories: (json['categories'] as List<dynamic>?)
              ?.where((e) => e != null)
              .map((e) => e.toString())
              .toList() ??
          const [],
      photoUrls: (json['photo_urls'] as List<dynamic>?)
              ?.where((e) => e != null)
              .map((e) => e.toString())
              .toList() ??
          const [],
      addressText:
          json['address_text']?.toString() ?? json['addressText']?.toString(),
      latitude: _toDouble(json['latitude']) ?? _toDouble(json['lat']) ?? 0.0,
      longitude: _toDouble(json['longitude']) ?? _toDouble(json['lng']) ?? 0.0,
      estimatedDistanceKm: _toDouble(json['estimated_distance_km']) ??
          _toDouble(json['distance_km']),
      assignedCollectorId: json['assigned_collector_id']?.toString(),
      citizenPhone:
          json['citizen_phone']?.toString() ?? json['phone']?.toString(),
      customerName:
          json['customer_name']?.toString() ?? json['customerName']?.toString(),
      weightCategory: json['weight_category']?.toString() ??
          json['weightCategory']?.toString(),
      preferredTimeSlot: json['preferred_time_slot']?.toString() ??
          json['timeSlot']?.toString(),
      notes: json['notes']?.toString() ??
          json['items_note']?.toString() ??
          json['itemsNote']?.toString(),
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString()) ?? DateTime.now()
          : DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'public_code': publicCode,
      'status': status,
      'categories': categories,
      'photo_urls': photoUrls,
      'address_text': addressText,
      'latitude': latitude,
      'longitude': longitude,
      'estimated_distance_km': estimatedDistanceKm,
      'assigned_collector_id': assignedCollectorId,
      'citizen_phone': citizenPhone,
      'customer_name': customerName,
      'weight_category': weightCategory,
      'preferred_time_slot': preferredTimeSlot,
      'created_at': createdAt.toIso8601String(),
    };
  }
}
