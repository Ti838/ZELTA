import 'dart:convert';
import 'dart:typed_data';

import 'alert_level.dart';

class MonitorStatus {
  const MonitorStatus({
    required this.level,
    required this.detail,
    this.distanceM,
    this.nearestM,
    this.laptopConnected = false,
    this.cameraConnected = false,
    this.cameraAgeS,
    this.fps = 0.0,
    this.serverAddress,
    this.snapshot,
    this.updatedAt,
    this.everConnected = false,
    this.silenced = false,
    this.isWatching = false,
    this.volumeLow = false,
  });

  final AlertLevel level;
  final String detail;
  final double? distanceM;
  final double? nearestM;
  final bool laptopConnected;
  final bool cameraConnected;
  final double? cameraAgeS;
  final double fps;
  final String? serverAddress;
  final Uint8List? snapshot;
  final DateTime? updatedAt;
  final bool everConnected;
  final bool silenced;
  final bool isWatching;
  final bool volumeLow;

  static const idle = MonitorStatus(
    level: AlertLevel.idle,
    detail: 'Tap Start Watching — Zelta will connect over local Wi-Fi',
  );

  MonitorStatus copyWith({
    AlertLevel? level,
    String? detail,
    double? distanceM,
    double? nearestM,
    bool? laptopConnected,
    bool? cameraConnected,
    double? cameraAgeS,
    double? fps,
    String? serverAddress,
    Uint8List? snapshot,
    DateTime? updatedAt,
    bool? everConnected,
    bool? silenced,
    bool? isWatching,
    bool? volumeLow,
  }) {
    return MonitorStatus(
      level: level ?? this.level,
      detail: detail ?? this.detail,
      distanceM: distanceM ?? this.distanceM,
      nearestM: nearestM ?? this.nearestM,
      laptopConnected: laptopConnected ?? this.laptopConnected,
      cameraConnected: cameraConnected ?? this.cameraConnected,
      cameraAgeS: cameraAgeS ?? this.cameraAgeS,
      fps: fps ?? this.fps,
      serverAddress: serverAddress ?? this.serverAddress,
      snapshot: snapshot ?? this.snapshot,
      updatedAt: updatedAt ?? this.updatedAt,
      everConnected: everConnected ?? this.everConnected,
      silenced: silenced ?? this.silenced,
      isWatching: isWatching ?? this.isWatching,
      volumeLow: volumeLow ?? this.volumeLow,
    );
  }

  /// Parses JSON returned by HTTP `/status`, WebSocket, or MQTT.
  factory MonitorStatus.fromJson(
    Map<String, dynamic> json, {
    required String serverAddress,
    required DateTime now,
  }) {
    Uint8List? frame;
    final b64 = (json['image_b64'] ?? json['frame_b64']) as String?;
    if (b64 != null && b64.isNotEmpty) {
      try {
        frame = base64Decode(b64);
      } catch (_) {}
    }
    return MonitorStatus(
      level: AlertLevel.fromWire(json['level'] as String?),
      detail: (json['text'] ?? json['message'] ?? json['detail'] ?? 'Watching').toString(),
      distanceM: (json['distance_m'] as num?)?.toDouble(),
      nearestM: (json['nearest_m'] as num?)?.toDouble(),
      laptopConnected: true,
      cameraConnected: json['camera_connected'] as bool? ?? true,
      cameraAgeS: (json['camera_age_s'] as num?)?.toDouble(),
      fps: (json['fps'] as num?)?.toDouble() ?? 0.0,
      serverAddress: serverAddress,
      snapshot: frame,
      updatedAt: now,
      everConnected: true,
      isWatching: true,
    );
  }

  /// Smart parser for ANY payload (JSON or plain text like "DANGER" / "CLEAR" / "WARNING").
  static MonitorStatus? fromAnyPayload(
    String raw, {
    required String serverAddress,
    required DateTime now,
  }) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    if (trimmed.startsWith('{')) {
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is Map<String, dynamic>) {
          return MonitorStatus.fromJson(decoded, serverAddress: serverAddress, now: now);
        }
      } catch (_) {
        return null;
      }
    }
    final upper = trimmed.toUpperCase();
    final level = switch (upper) {
      'CLEAR' || 'SAFE' || 'OK' => AlertLevel.clear,
      'WARNING' || 'WARN' => AlertLevel.warning,
      'DANGER' || 'ALERT' || 'ALARM' => AlertLevel.danger,
      'FAULT' || 'OFFLINE' || 'ERROR' => AlertLevel.fault,
      _ => null,
    };
    if (level == null) return null;
    return MonitorStatus(
      level: level,
      detail: level.title,
      laptopConnected: true,
      cameraConnected: level != AlertLevel.fault,
      serverAddress: serverAddress,
      updatedAt: now,
      everConnected: true,
      isWatching: true,
    );
  }
}
