import 'dart:convert';

import 'alert_level.dart';

class AlertEvent {
  const AlertEvent({
    required this.level,
    required this.detail,
    required this.timestamp,
    this.distanceM,
  });

  final AlertLevel level;
  final String detail;
  final DateTime timestamp;
  final double? distanceM;

  Map<String, dynamic> toJson() => {
        'level': level.wire,
        'detail': detail,
        'timestamp': timestamp.toIso8601String(),
        if (distanceM != null) 'distance_m': distanceM,
      };

  factory AlertEvent.fromJson(Map<String, dynamic> json) => AlertEvent(
        level: AlertLevel.fromWire(json['level'] as String?),
        detail: (json['detail'] as String?) ?? '',
        timestamp: DateTime.tryParse(json['timestamp'] as String? ?? '') ?? DateTime.now(),
        distanceM: (json['distance_m'] as num?)?.toDouble(),
      );

  static String encodeList(List<AlertEvent> events) =>
      jsonEncode(events.map((e) => e.toJson()).toList());

  static List<AlertEvent> decodeList(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .whereType<Map<String, dynamic>>()
          .map(AlertEvent.fromJson)
          .toList();
    } catch (_) {
      return const [];
    }
  }
}
