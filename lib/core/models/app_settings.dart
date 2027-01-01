import 'package:flutter/material.dart';

enum ConnectionMode {
  http,
  websocket,
  mqtt,
  sse,
  tcp;

  String get label => switch (this) {
        ConnectionMode.http => 'HTTP',
        ConnectionMode.websocket => 'WS',
        ConnectionMode.mqtt => 'MQTT',
        ConnectionMode.sse => 'SSE',
        ConnectionMode.tcp => 'TCP',
      };

  int get defaultPort => switch (this) {
        ConnectionMode.http => 8000,
        ConnectionMode.websocket => 8000,
        ConnectionMode.mqtt => 1883,
        ConnectionMode.sse => 8000,
        ConnectionMode.tcp => 9000,
      };
}

class ServerEndpoint {
  const ServerEndpoint(this.host, this.port);

  final String host;
  final int port;

  String get display => '$host:$port';
  Uri statusUri() => Uri.http(display, '/status');
  Uri frameUri() => Uri.http(display, '/frame.jpg');
  Uri configUri() => Uri.http(display, '/config');
  Uri eventsUri() => Uri.http(display, '/events');
  Uri wsUri(String path) {
    final normalized = path.trim().isEmpty
        ? '/ws'
        : (path.trim().startsWith('/') ? path.trim() : '/${path.trim()}');
    return Uri(scheme: 'ws', host: host, port: port, path: normalized);
  }

  /// Parses `"host"`, `"host:port"`, or URL (`http://`, `ws://`, `mqtt://`).
  static ServerEndpoint? tryParse(String raw, {int defaultPort = 8000}) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final clean = trimmed
        .replaceFirst(RegExp(r'^(https?|wss?|mqtts?)://', caseSensitive: false), '')
        .split('/')
        .first;
    final parts = clean.split(':');
    if (parts.isEmpty || parts.length > 2) return null;
    final host = parts[0].trim();
    if (host.isEmpty || host.contains(' ')) return null;
    final port = parts.length == 2 ? int.tryParse(parts[1].trim()) : defaultPort;
    if (port == null || port < 1 || port > 65535) return null;
    return ServerEndpoint(host, port);
  }
}

class AppSettings {
  const AppSettings({
    this.childLabel = '',
    this.connectionMode = ConnectionMode.http,
    this.laptopAddress = '',
    this.lastDiscoveredAddress = '',
    this.wsPath = '/ws',
    this.mqttTopic = 'zelta/status',
    this.mqttFrameTopic = 'zelta/frame',
    this.mqttUsername = '',
    this.mqttPassword = '',
    this.beaconPort = 47800,
    this.pollingIntervalMs = 350,
    this.faultTimeoutS = 3,
    this.dangerDistanceM = 2.0,
    this.snapshotEnabled = true,
    this.soundEnabled = true,
    this.vibrationEnabled = true,
    this.alertOnWarning = true,
    this.alertOnFault = true,
    this.reAlertAfterS = 0,
    this.themeMode = ThemeMode.dark,
  });

  final String childLabel;
  final ConnectionMode connectionMode;
  final String laptopAddress;
  final String lastDiscoveredAddress;
  final String wsPath;
  final String mqttTopic;
  final String mqttFrameTopic;
  final String mqttUsername;
  final String mqttPassword;
  final int beaconPort;
  final int pollingIntervalMs;
  final int faultTimeoutS;
  final double dangerDistanceM;
  final bool snapshotEnabled;
  final bool soundEnabled;
  final bool vibrationEnabled;
  final bool alertOnWarning;
  final bool alertOnFault;
  final int reAlertAfterS;
  final ThemeMode themeMode;

  static const defaults = AppSettings();

  AppSettings copyWith({
    String? childLabel,
    ConnectionMode? connectionMode,
    String? laptopAddress,
    String? lastDiscoveredAddress,
    String? wsPath,
    String? mqttTopic,
    String? mqttFrameTopic,
    String? mqttUsername,
    String? mqttPassword,
    int? beaconPort,
    int? pollingIntervalMs,
    int? faultTimeoutS,
    double? dangerDistanceM,
    bool? snapshotEnabled,
    bool? soundEnabled,
    bool? vibrationEnabled,
    bool? alertOnWarning,
    bool? alertOnFault,
    int? reAlertAfterS,
    ThemeMode? themeMode,
  }) {
    return AppSettings(
      childLabel: childLabel ?? this.childLabel,
      connectionMode: connectionMode ?? this.connectionMode,
      laptopAddress: laptopAddress ?? this.laptopAddress,
      lastDiscoveredAddress: lastDiscoveredAddress ?? this.lastDiscoveredAddress,
      wsPath: wsPath ?? this.wsPath,
      mqttTopic: mqttTopic ?? this.mqttTopic,
      mqttFrameTopic: mqttFrameTopic ?? this.mqttFrameTopic,
      mqttUsername: mqttUsername ?? this.mqttUsername,
      mqttPassword: mqttPassword ?? this.mqttPassword,
      beaconPort: beaconPort ?? this.beaconPort,
      pollingIntervalMs: pollingIntervalMs ?? this.pollingIntervalMs,
      faultTimeoutS: faultTimeoutS ?? this.faultTimeoutS,
      dangerDistanceM: dangerDistanceM ?? this.dangerDistanceM,
      snapshotEnabled: snapshotEnabled ?? this.snapshotEnabled,
      soundEnabled: soundEnabled ?? this.soundEnabled,
      vibrationEnabled: vibrationEnabled ?? this.vibrationEnabled,
      alertOnWarning: alertOnWarning ?? this.alertOnWarning,
      alertOnFault: alertOnFault ?? this.alertOnFault,
      reAlertAfterS: reAlertAfterS ?? this.reAlertAfterS,
      themeMode: themeMode ?? this.themeMode,
    );
  }
}

