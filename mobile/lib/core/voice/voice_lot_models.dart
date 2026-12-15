import '../../core/ml/material_classifier.dart';
import '../../data/repositories/price_repository.dart';

enum VoiceIntakePhase {
  idle,
  requestingPermission,
  recording,
  processing,
  result,
  error,
}

enum VoicePermissionStatus {
  granted,
  denied,
  permanentlyDenied,
}

class VoiceApiException implements Exception {
  const VoiceApiException({
    required this.code,
    required this.message,
    this.statusCode,
  });

  final String code;
  final String message;
  final int? statusCode;

  @override
  String toString() =>
      'VoiceApiException($code, statusCode: $statusCode): $message';
}

/// One parsed item inside a multi-item (batch) voice utterance.
class ParsedVoiceLotItem {
  const ParsedVoiceLotItem({
    required this.category,
    required this.weightKg,
    this.confidence = 'low',
    this.rawSegment = '',
  });

  final String category;
  final double weightKg;
  final String confidence;
  final String rawSegment;

  /// Canonical mobile category id, or null when the backend category is not
  /// recognized by this build of the app.
  String? get normalizedCategory =>
      VoiceLotParseResult.normalizeCategoryName(category);

  /// Finite, positive weight within platform limits, or null.
  double? get validWeightKg => VoiceLotParseResult.sanitizeWeight(weightKg);

  factory ParsedVoiceLotItem.fromJson(Map<String, dynamic> json) {
    final rawWeight = json['weight_kg'];
    double parsedWeight = 0.0;
    if (rawWeight is num) {
      parsedWeight = rawWeight.toDouble();
    } else if (rawWeight is String) {
      parsedWeight = double.tryParse(rawWeight) ?? 0.0;
    }
    return ParsedVoiceLotItem(
      category: (json['category'] ?? '').toString(),
      weightKg: parsedWeight,
      confidence: (json['confidence'] ?? 'low').toString(),
      rawSegment: (json['raw_segment'] ?? '').toString(),
    );
  }
}

class VoiceLotParseResult {
  const VoiceLotParseResult({
    required this.transcript,
    required this.category,
    required this.weightKg,
    required this.confidence,
    required this.status,
    required this.source,
    required this.requiresConfirmation,
    this.clarificationPrompt,
    this.items = const <ParsedVoiceLotItem>[],
  });

  final String transcript;
  final String? category;
  final double? weightKg;
  final String confidence;
  final String status;
  final String source;
  final bool requiresConfirmation;
  final String? clarificationPrompt;

  /// Parsed items for a multi-item utterance. Empty for legacy single-item
  /// responses so existing flows behave identically.
  final List<ParsedVoiceLotItem> items;

  static const double maxValidWeightKg = 10000.0;

  static final Set<String> _validCategoryIds =
      MaterialClassifier.categories.map((c) => c['id'] as String).toSet();

  /// True only when at least two items were parsed AND every item carries a
  /// recognized category and a positive weight.
  bool get isValidMultiItemBatch {
    if (items.length < 2) return false;
    for (final item in items) {
      if (item.normalizedCategory == null) return false;
      final w = item.validWeightKg;
      if (w == null || w <= 0) return false;
    }
    return true;
  }

  /// Maps an arbitrary backend category label to the canonical category id.
  static String? normalizeCategoryName(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final mapped = PriceRepository.normalizeCategory(raw.trim());
    return _validCategoryIds.contains(mapped) ? mapped : null;
  }

  /// Returns the weight when it is finite, positive and within limits.
  static double? sanitizeWeight(double? w) {
    if (w == null || !w.isFinite || w <= 0 || w > maxValidWeightKg) {
      return null;
    }
    return w;
  }

  /// Maps backend category (e.g. "Motors & Magnets", "Mixed Plastics")
  /// to the mobile platform's canonical category ID, or null if invalid.
  String? get normalizedCategory => normalizeCategoryName(category);

  /// Returns finite, positive weight within platform limits, or null.
  double? get validWeightKg => sanitizeWeight(weightKg);

  factory VoiceLotParseResult.fromJson(Map<String, dynamic> json) {
    final rawWeight = json['weight_kg'];
    double? parsedWeight;
    if (rawWeight is num) {
      parsedWeight = rawWeight.toDouble();
    } else if (rawWeight is String) {
      parsedWeight = double.tryParse(rawWeight);
    }

    return VoiceLotParseResult(
      transcript: (json['transcript'] ?? '').toString(),
      category: json['category']?.toString(),
      weightKg: parsedWeight,
      confidence: (json['confidence'] ?? 'low').toString(),
      status: (json['status'] ?? 'failed').toString(),
      source: (json['source'] ?? 'deterministic').toString(),
      requiresConfirmation: json['requires_confirmation'] as bool? ?? true,
      clarificationPrompt: json['clarification_prompt']?.toString(),
      items: _parseItems(json['items']),
    );
  }

  static List<ParsedVoiceLotItem> _parseItems(dynamic raw) {
    if (raw is! List) return const <ParsedVoiceLotItem>[];
    final parsed = <ParsedVoiceLotItem>[];
    for (final entry in raw) {
      if (entry is Map) {
        parsed.add(
          ParsedVoiceLotItem.fromJson(
            entry.map((k, v) => MapEntry(k.toString(), v)),
          ),
        );
      }
    }
    return List<ParsedVoiceLotItem>.unmodifiable(parsed);
  }
}

class VoiceLocalization {
  VoiceLocalization._();

  static String speakToFillLabel(String locale) {
    switch (locale) {
      case 'hi':
        return 'बोलकर भरें';
      case 'en':
        return 'Speak to Fill';
      default:
        return 'बोलून माहिती भरा';
    }
  }

  static String scanWithEdgeAiLabel(String locale) {
    switch (locale) {
      case 'hi':
        return 'Edge AI से स्कैन करें';
      case 'en':
        return 'Scan with Edge AI';
      default:
        return 'Edge AI ने स्कॅन करा';
    }
  }

  static String privacyAndNetworkNote(String locale) {
    switch (locale) {
      case 'hi':
        return 'आवाज़ पहचान के लिए इंटरनेट ज़रूरी है। छोटी रिकॉर्डिंग सुरक्षित रूप से क्लाउड पर भेजी जाती है और तुरंत हटा दी जाती है।';
      case 'en':
        return 'Voice recognition requires internet. Your short recording is sent for cloud processing and immediately deleted.';
      default:
        return 'आवाज ओळखण्यासाठी इंटरनेट आवश्यक आहे. लहान रेकॉर्डिंग क्लाउडवर प्रक्रिया करून लगेच हटवले जाते.';
    }
  }

  static String samplePhrase(String locale) {
    switch (locale) {
      case 'hi':
        return 'जैसे: "बीस किलो पीसीबी"';
      case 'en':
        return 'e.g. "Twenty kg PCB"';
      default:
        return 'उदा. "वीस किलो पीसीबी"';
    }
  }

  static String stopAndFillLabel(String locale) {
    switch (locale) {
      case 'hi':
        return 'रुकें और भरें';
      case 'en':
        return 'Stop & Fill';
      default:
        return 'थांबा आणि भरा';
    }
  }

  static String cancelLabel(String locale) {
    switch (locale) {
      case 'hi':
        return 'रद्द करें';
      case 'en':
        return 'Cancel';
      default:
        return 'रद्द करा';
    }
  }

  static String processingLabel(String locale) {
    switch (locale) {
      case 'hi':
        return 'आवाज़ से जानकारी भरी जा रही है...';
      case 'en':
        return 'Processing voice input...';
      default:
        return 'आवाजातून माहिती भरली जात आहे...';
    }
  }

  static String unavailableBannerText(String locale) {
    switch (locale) {
      case 'hi':
        return 'अभी आवाज़ सेवा उपलब्ध नहीं है। नीचे माल का प्रकार और वजन चुनें।';
      case 'en':
        return 'Voice service is unavailable. Select category and weight below.';
      default:
        return 'सध्या आवाज सेवा उपलब्ध नाही. खाली मालाचा प्रकार आणि वजन निवडा.';
    }
  }

  static String permissionDeniedText(String locale, {bool permanent = false}) {
    if (permanent) {
      switch (locale) {
        case 'hi':
          return 'माइक्रोफ़ोन अनुमति स्थायी रूप से बंद है। ऐप सेटिंग्स से अनुमति दें या नीचे मैन्युअल रूप से चुनें।';
        case 'en':
          return 'Microphone permission is permanently denied. Enable it in Settings or enter details manually below.';
        default:
          return 'मायक्रोफोन परवानगी कायमची बंद आहे. सेटिंग्जमधून परवानगी द्या किंवा खाली स्वतः निवडा.';
      }
    }
    switch (locale) {
      case 'hi':
        return 'बोलकर भरने के लिए माइक्रोफ़ोन अनुमति आवश्यक है। आप नीचे मैन्युअल रूप से भी चुन सकते हैं।';
      case 'en':
        return 'Microphone permission is needed for voice input. You can still select category and weight below.';
      default:
        return 'बोलून भरण्यासाठी मायक्रोफोन परवानगी आवश्यक आहे. तुम्ही खाली स्वतः देखील निवडू शकता.';
    }
  }

  static String localizedCategoryName(String categoryId, String locale) {
    switch (categoryId) {
      case 'PCB':
        return locale == 'en' ? 'PCB' : 'पीसीबी';
      case 'Cables':
        return locale == 'en' ? 'Cables' : (locale == 'hi' ? 'केबल' : 'केबल');
      case 'Batteries':
        return locale == 'en'
            ? 'Batteries'
            : (locale == 'hi' ? 'बैटरी' : 'बॅटरी');
      case 'LCD':
        return locale == 'en' ? 'LCD' : 'एलसीडी';
      case 'Motors_Magnets':
        return locale == 'en' ? 'Motors & Magnets' : 'मोटर';
      case 'CRT':
        return locale == 'en' ? 'CRT' : 'सीआरटी';
      case 'Mixed_Plastics':
        return locale == 'en' ? 'Mixed Plastics' : 'प्लास्टिक';
      case 'Other':
        return locale == 'en' ? 'Other' : (locale == 'hi' ? 'अन्य' : 'इतर');
      default:
        return categoryId;
    }
  }

  /// Builds short localized confirmation speech announcing ONLY resolved,
  /// non-conflicting fields.
  static String buildTtsConfirmation({
    required String locale,
    String? resolvedCategory,
    double? resolvedWeightKg,
  }) {
    final parts = <String>[];
    if (resolvedCategory != null) {
      parts.add(localizedCategoryName(resolvedCategory, locale));
    }
    if (resolvedWeightKg != null) {
      final wStr = resolvedWeightKg.truncateToDouble() == resolvedWeightKg
          ? resolvedWeightKg.toStringAsFixed(0)
          : resolvedWeightKg.toStringAsFixed(2);
      parts.add(locale == 'en' ? '$wStr kg' : '$wStr किलो');
    }

    if (parts.isEmpty) return '';

    final summary = parts.join(', ');
    switch (locale) {
      case 'hi':
        return '$summary। क्या जानकारी सही है?';
      case 'en':
        return '$summary. Are these details correct?';
      default:
        return '$summary. माहिती बरोबर आहे का?';
    }
  }
}
