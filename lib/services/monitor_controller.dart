import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../core/models/alert_event.dart';
import '../core/models/alert_level.dart';
import '../core/models/app_settings.dart';
import '../core/models/monitor_status.dart';
import '../core/platform/alarm_bridge.dart';
import 'discovery_service.dart';
import 'mqtt_service.dart';
import 'server_client.dart';
import 'settings_store.dart';
import 'sse_client.dart';
import 'tcp_client.dart';
import 'ws_client.dart';

/// Pure fail-safe alarm rule with escalation break-silence & optional auto re-alert.
class AlarmRule {
  AlertLevel? _silencedLevel;
  DateTime? _silencedAt;

  AlertLevel? get silencedLevel => _silencedLevel;

  AlertLevel soundFor(
    AlertLevel level, {
    required bool everConnected,
    bool alertOnWarning = true,
    bool alertOnFault = true,
    int reAlertAfterS = 0,
    DateTime? now,
  }) {
    final clock = now ?? DateTime.now();
    if (level != _silencedLevel) {
      _silencedLevel = null;
      _silencedAt = null;
    } else if (_silencedAt != null &&
        reAlertAfterS > 0 &&
        clock.difference(_silencedAt!).inSeconds >= reAlertAfterS) {
      _silencedLevel = null;
      _silencedAt = null;
    }

    if (level == AlertLevel.idle || level == AlertLevel.clear) {
      return AlertLevel.idle;
    }
    if (level == AlertLevel.warning && !alertOnWarning) {
      return AlertLevel.idle;
    }
    if (level == AlertLevel.fault && (!everConnected || !alertOnFault)) {
      return AlertLevel.idle;
    }
    return _silencedLevel != null ? AlertLevel.idle : level;
  }

  void silence(AlertLevel currentLevel, {DateTime? now}) {
    _silencedLevel = currentLevel;
    _silencedAt = now ?? DateTime.now();
  }

  void reset() {
    _silencedLevel = null;
    _silencedAt = null;
  }
}

class MonitorController extends ChangeNotifier {
  MonitorController({
    SettingsStore? store,
    ServerClient? client,
    WsClient? wsClient,
    MqttService? mqttService,
    SseClient? sseClient,
    TcpClient? tcpClient,
    AlarmBridge? alarmBridge,
  })  : _store = store ?? SettingsStore(),
        _client = client ?? ServerClient(),
        _ws = wsClient ?? WsClient(),
        _mqtt = mqttService ?? MqttService(),
        _sse = sseClient ?? SseClient(),
        _tcp = tcpClient ?? TcpClient() {
    _alarm = alarmBridge ??
        AlarmBridge(
          onSilenceFromNotification: silence,
          onStopFromNotification: stopWatching,
        );
  }

  final SettingsStore _store;
  final ServerClient _client;
  final WsClient _ws;
  final MqttService _mqtt;
  final SseClient _sse;
  final TcpClient _tcp;
  late final AlarmBridge _alarm;

  static const int maxHistory = 50;

  AppSettings _settings = AppSettings.defaults;
  AppSettings get settings => _settings;

  MonitorStatus _status = MonitorStatus.idle;
  MonitorStatus get status => _status;

  List<AlertEvent> _history = const [];
  List<AlertEvent> get history => _history;

  bool _loaded = false;
  bool get loaded => _loaded;

  bool _wantSnapshot = true;
  bool _loopActive = false;
  bool _demoActive = false;
  DateTime? _lastGoodResponse;
  ServerEndpoint? _activeEndpoint;
  AlertLevel _lastLoggedLevel = AlertLevel.idle;
  final AlarmRule _alarmRule = AlarmRule();
  Uint8List? _lastSnapshot;
  Timer? _streamWatchdog;
  bool _streamConnected = false;

  Future<void> init() async {
    _settings = await _store.loadSettings();
    _history = await _store.loadHistory();
    final low = await _alarm.isVolumeLow();
    _status = _status.copyWith(volumeLow: low);
    _loaded = true;
    notifyListeners();
  }

  void setSnapshotVisible(bool visible) {
    _wantSnapshot = visible;
  }

  Future<void> updateSettings(AppSettings next, {bool syncToServer = false}) async {
    _settings = next;
    _activeEndpoint = ServerEndpoint.tryParse(
      _settings.laptopAddress,
      defaultPort: _settings.connectionMode.defaultPort,
    );
    await _store.saveSettings(_settings);
    notifyListeners();

    if (syncToServer && _settings.connectionMode == ConnectionMode.http) {
      final target = _activeEndpoint ??
          ServerEndpoint.tryParse(_settings.lastDiscoveredAddress);
      if (target != null) {
        await _client.pushDangerDistance(target, _settings.dangerDistanceM);
      }
    }
  }

  Future<void> setThemeMode(ThemeMode mode) =>
      updateSettings(_settings.copyWith(themeMode: mode));

  Future<bool> saveSettings(AppSettings next) async {
    _settings = next;
    _activeEndpoint = ServerEndpoint.tryParse(
      _settings.laptopAddress,
      defaultPort: _settings.connectionMode.defaultPort,
    );
    await _store.saveSettings(_settings);
    notifyListeners();

    if (_settings.connectionMode == ConnectionMode.http) {
      final target = _activeEndpoint ??
          ServerEndpoint.tryParse(_settings.lastDiscoveredAddress);
      if (target != null) {
        return _client.pushDangerDistance(target, _settings.dangerDistanceM);
      }
    }
    return true;
  }

  Future<void> resetDefaults() async {
    await saveSettings(AppSettings.defaults.copyWith(themeMode: _settings.themeMode));
  }

  /// Tests connectivity using whichever protocol (HTTP / WS / MQTT) is selected.
  Future<String?> testConnection(
    String rawAddress, {
    ConnectionMode? mode,
    String? wsPath,
    String? mqttUser,
    String? mqttPass,
  }) async {
    final activeMode = mode ?? _settings.connectionMode;
    var endpoint = ServerEndpoint.tryParse(
      rawAddress,
      defaultPort: activeMode.defaultPort,
    );
    if (endpoint == null && activeMode == ConnectionMode.http) {
      endpoint = await DiscoveryService(beaconPort: _settings.beaconPort).discover();
    }
    if (endpoint == null) {
      return 'Enter a valid server IP (e.g. 192.168.1.50:${activeMode.defaultPort})';
    }

    switch (activeMode) {
      case ConnectionMode.http:
        try {
          final result = await _client.fetchStatus(endpoint);
          _settings = _settings.copyWith(lastDiscoveredAddress: endpoint.display);
          await _store.saveSettings(_settings);
          notifyListeners();
          return 'HTTP OK · ${endpoint.display} (${result.cameraConnected ? "camera live" : "camera offline"})';
        } catch (_) {
          return 'Could not reach HTTP server at ${endpoint.display}';
        }
      case ConnectionMode.websocket:
        final ok = await _ws.test(endpoint, wsPath ?? _settings.wsPath);
        return ok
            ? 'WebSocket OK · ${endpoint.wsUri(wsPath ?? _settings.wsPath)}'
            : 'Could not connect WebSocket at ${endpoint.wsUri(wsPath ?? _settings.wsPath)}';
      case ConnectionMode.mqtt:
        final ok = await _mqtt.test(
          endpoint,
          username: mqttUser ?? _settings.mqttUsername,
          password: mqttPass ?? _settings.mqttPassword,
        );
        return ok
            ? 'MQTT Broker OK · ${endpoint.display}'
            : 'Could not connect to MQTT broker at ${endpoint.display}';
      case ConnectionMode.sse:
        final ok = await _sse.test(endpoint);
        return ok ? 'SSE Stream OK · ${endpoint.eventsUri()}' : 'Could not connect SSE at ${endpoint.eventsUri()}';
      case ConnectionMode.tcp:
        final ok = await _tcp.test(endpoint);
        return ok ? 'Raw TCP OK · ${endpoint.display}' : 'Could not connect TCP at ${endpoint.display}';
    }
  }

  Future<void> startWatching() async {
    if (_loopActive) return;
    _demoActive = false;
    _loopActive = true;
    _lastGoodResponse = null;
    _lastLoggedLevel = AlertLevel.idle;
    _alarmRule.reset();
    _activeEndpoint = ServerEndpoint.tryParse(
      _settings.laptopAddress,
      defaultPort: _settings.connectionMode.defaultPort,
    );

    await _alarm.startService();
    final modeLabel = _settings.connectionMode.label;
    _status = MonitorStatus(
      level: AlertLevel.fault,
      detail: _activeEndpoint == null
          ? 'Looking for $modeLabel server on local Wi-Fi...'
          : 'Connecting via $modeLabel to ${_activeEndpoint!.display}...',
      isWatching: true,
      everConnected: false,
      serverAddress: _activeEndpoint != null ? '$modeLabel · ${_activeEndpoint!.display}' : null,
      volumeLow: await _alarm.isVolumeLow(),
    );
    notifyListeners();

    switch (_settings.connectionMode) {
      case ConnectionMode.http:
        unawaited(_pollLoop());
      case ConnectionMode.websocket:
        unawaited(_streamLoop(mode: ConnectionMode.websocket));
      case ConnectionMode.mqtt:
        unawaited(_streamLoop(mode: ConnectionMode.mqtt));
      case ConnectionMode.sse:
        unawaited(_streamLoop(mode: ConnectionMode.sse));
      case ConnectionMode.tcp:
        unawaited(_streamLoop(mode: ConnectionMode.tcp));
    }
  }

  Future<void> stopWatching() async {
    _loopActive = false;
    _demoActive = false;
    _streamConnected = false;
    _streamWatchdog?.cancel();
    _streamWatchdog = null;
    await _ws.disconnect();
    await _mqtt.disconnect();
    await _sse.disconnect();
    await _tcp.disconnect();
    _alarmRule.reset();
    _lastLoggedLevel = AlertLevel.idle;
    await _alarm.stopService();
    _status = MonitorStatus.idle.copyWith(volumeLow: await _alarm.isVolumeLow());
    _lastSnapshot = null;
    notifyListeners();
  }

  /// Offline demo/simulation mode so every alert state & option can be tested without any server.
  Future<void> simulate(AlertLevel? level) async {
    if (level == null || level == AlertLevel.idle) {
      await stopWatching();
      return;
    }
    _loopActive = false;
    _demoActive = true;
    await _ws.disconnect();
    await _mqtt.disconnect();
    await _sse.disconnect();
    await _tcp.disconnect();
    await _alarm.startService();
    final (String detail, double? dist) = switch (level) {
      AlertLevel.clear => ('[Demo] No water in view', null),
      AlertLevel.warning => ('[Demo] Water about 3.4 m away', 3.4),
      AlertLevel.danger => ('[Demo] Water about 1.1 m away', 1.1),
      AlertLevel.fault => ('[Demo] Camera signal lost', null),
      AlertLevel.idle => ('', null),
    };
    await _applyStatus(
      MonitorStatus(
        level: level,
        detail: detail,
        distanceM: dist,
        nearestM: dist,
        laptopConnected: level != AlertLevel.fault,
        cameraConnected: level != AlertLevel.fault,
        fps: level == AlertLevel.fault ? 0.0 : 6.0,
        serverAddress: 'DEMO MODE',
        updatedAt: DateTime.now(),
        everConnected: true,
        isWatching: true,
        volumeLow: await _alarm.isVolumeLow(),
      ),
    );
  }

  Future<void> silence() async {
    if (!_status.isWatching) return;
    _alarmRule.silence(_status.level);
    await _alarm.silence();
    _status = _status.copyWith(silenced: true);
    notifyListeners();
  }

  Future<void> testAlarm([AlertLevel level = AlertLevel.danger]) => _alarm.testAlarm(
        level: level,
        soundEnabled: _settings.soundEnabled,
        vibrationEnabled: _settings.vibrationEnabled,
      );

  Future<void> openAlarmSettings() => _alarm.openAlarmSettings();
  Future<bool> areNotificationsEnabled() => _alarm.areNotificationsEnabled();
  Future<void> openNotificationSettings() => _alarm.openNotificationSettings();
  Future<bool> canUseFullScreenIntent() => _alarm.canUseFullScreenIntent();
  Future<void> openFullScreenIntentSettings() => _alarm.openFullScreenIntentSettings();
  Future<bool> isIgnoringBatteryOptimizations() => _alarm.isIgnoringBatteryOptimizations();
  Future<void> requestIgnoreBatteryOptimizations() => _alarm.requestIgnoreBatteryOptimizations();

  Future<void> clearHistory() async {
    _history = const [];
    await _store.saveHistory(_history);
    notifyListeners();
  }

  String exportHistoryText() {
    if (_history.isEmpty) return 'No alerts recorded.';
    return _history
        .map((e) {
          final ts = e.timestamp.toIso8601String().replaceFirst('T', ' ').split('.').first;
          final d = e.distanceM != null ? ' (${e.distanceM!.toStringAsFixed(1)} m)' : '';
          return '[$ts] ${e.level.wire}: ${e.detail}$d';
        })
        .join('\n');
  }

  @visibleForTesting
  static AlertLevel resolveFaultLevel(AlertLevel previous) {
    return previous == AlertLevel.danger ? AlertLevel.danger : AlertLevel.fault;
  }

  /// Ensures the user's Danger Distance slider ALWAYS works on HTTP, WS, and MQTT
  /// even if the server doesn't apply POST /config.
  @visibleForTesting
  static AlertLevel applyLocalDistanceThreshold({
    required AlertLevel serverLevel,
    required double? distanceM,
    required double? nearestM,
    required double dangerDistanceM,
  }) {
    if (serverLevel == AlertLevel.fault || serverLevel == AlertLevel.idle) {
      return serverLevel;
    }
    final d = nearestM ?? distanceM;
    if (d == null) return serverLevel;
    if (d <= dangerDistanceM) return AlertLevel.danger;
    return serverLevel == AlertLevel.clear ? AlertLevel.clear : AlertLevel.warning;
  }

  Future<void> _streamLoop({required ConnectionMode mode}) async {
    while (_loopActive && !_demoActive) {
      final modeLabel = mode.label;
      final endpoint = ServerEndpoint.tryParse(
        _settings.laptopAddress,
        defaultPort: mode.defaultPort,
      );
      if (endpoint == null) {
        await _handleDisconnect('Set the $modeLabel server IP in Settings');
        await Future<void>.delayed(const Duration(seconds: 1));
        continue;
      }

      if (!_streamConnected) {
        try {
          switch (mode) {
            case ConnectionMode.mqtt:
              await _mqtt.connect(
                endpoint,
                statusTopic: _settings.mqttTopic,
                frameTopic: _settings.snapshotEnabled ? _settings.mqttFrameTopic : '',
                username: _settings.mqttUsername,
                password: _settings.mqttPassword,
                onStatus: _onStreamStatus,
                onFrame: (jpeg) {
                  if (_wantSnapshot && _settings.snapshotEnabled) {
                    _lastSnapshot = jpeg;
                    _status = _status.copyWith(snapshot: jpeg);
                    notifyListeners();
                  }
                },
                onDisconnected: () => _streamConnected = false,
              );
            case ConnectionMode.websocket:
              await _ws.connect(
                endpoint,
                _settings.wsPath,
                onStatus: _onStreamStatus,
                onDisconnected: () => _streamConnected = false,
              );
            case ConnectionMode.sse:
              await _sse.connect(
                endpoint,
                onStatus: _onStreamStatus,
                onDisconnected: () => _streamConnected = false,
              );
            case ConnectionMode.tcp:
              await _tcp.connect(
                endpoint,
                onStatus: _onStreamStatus,
                onDisconnected: () => _streamConnected = false,
              );
            case ConnectionMode.http:
              break;
          }
          _streamConnected = true;
          _lastGoodResponse = DateTime.now();
          _status = _status.copyWith(
            laptopConnected: true,
            serverAddress: '$modeLabel · ${endpoint.display}',
            detail: 'Connected — waiting for first alert message',
            everConnected: true,
          );
          notifyListeners();
        } catch (_) {
          _streamConnected = false;
          await _handleDisconnect('Lost $modeLabel connection to ${endpoint.display}');
        }
      }
      await Future<void>.delayed(const Duration(seconds: 1));
    }
  }
  void _onStreamStatus(MonitorStatus fresh) {
    if (!_loopActive || _demoActive) return;
    _lastGoodResponse = DateTime.now();
    if (fresh.snapshot != null) _lastSnapshot = fresh.snapshot;
    unawaited(
      _applyStatus(
        fresh.copyWith(
          snapshot: _settings.snapshotEnabled ? _lastSnapshot : null,
          everConnected: true,
          isWatching: true,
          volumeLow: _status.volumeLow,
        ),
      ),
    );
  }

  Future<void> _pollLoop() async {
    var tick = 0;
    while (_loopActive && !_demoActive) {
      tick++;
      try {
        final endpoint = await _resolveHttpEndpoint();
        if (!_loopActive) break;
        if (endpoint == null) {
          await _handleDisconnect('Server not found. Check Wi-Fi or set IP in Settings.');
        } else {
          final fresh = await _client.fetchStatus(endpoint);
          if (!_loopActive) break;
          _lastGoodResponse = DateTime.now();
          if (_settings.lastDiscoveredAddress != endpoint.display) {
            _settings = _settings.copyWith(lastDiscoveredAddress: endpoint.display);
            unawaited(_store.saveSettings(_settings));
          }
          if (_wantSnapshot && _settings.snapshotEnabled) {
            final bytes = await _client.fetchSnapshot(endpoint);
            if (bytes != null) _lastSnapshot = bytes;
          }
          final volumeLow = tick % 6 == 0 ? await _alarm.isVolumeLow() : _status.volumeLow;
          await _applyStatus(
            fresh.copyWith(
              serverAddress: 'HTTP · ${endpoint.display}',
              snapshot: _settings.snapshotEnabled ? _lastSnapshot : null,
              everConnected: true,
              isWatching: true,
              volumeLow: volumeLow,
            ),
          );
        }
      } catch (_) {
        if (!_loopActive) break;
        await _handleDisconnect('Lost connection to server');
      }
      if (!_loopActive) break;
      await Future<void>.delayed(Duration(milliseconds: _settings.pollingIntervalMs));
    }
  }

  Future<ServerEndpoint?> _resolveHttpEndpoint() async {
    final fixed = ServerEndpoint.tryParse(_settings.laptopAddress);
    if (fixed != null) {
      _activeEndpoint = fixed;
      return fixed;
    }
    if (_activeEndpoint != null) return _activeEndpoint;
    final discovered =
        await DiscoveryService(beaconPort: _settings.beaconPort).discover();
    if (discovered != null) {
      _activeEndpoint = discovered;
      return discovered;
    }
    return ServerEndpoint.tryParse(_settings.lastDiscoveredAddress);
  }

  Future<void> _handleDisconnect(String reason) async {
    final now = DateTime.now();
    final lastGood = _lastGoodResponse;
    final timedOut = lastGood == null ||
        now.difference(lastGood) >= Duration(seconds: _settings.faultTimeoutS);
    if (!timedOut) return;

    if (_settings.connectionMode == ConnectionMode.http &&
        ServerEndpoint.tryParse(_settings.laptopAddress) == null) {
      _activeEndpoint = null;
    }
    final nextLevel = resolveFaultLevel(_status.level);
    final detail = nextLevel == AlertLevel.danger
        ? 'Connection lost during DANGER — check the child immediately!'
        : reason;
    await _applyStatus(
      _status.copyWith(
        level: nextLevel,
        detail: detail,
        laptopConnected: false,
        cameraConnected: false,
        fps: 0.0,
        isWatching: true,
        updatedAt: now,
        volumeLow: await _alarm.isVolumeLow(),
      ),
    );
  }

  Future<void> _applyStatus(MonitorStatus rawNext) async {
    final adjustedLevel = applyLocalDistanceThreshold(
      serverLevel: rawNext.level,
      distanceM: rawNext.distanceM,
      nearestM: rawNext.nearestM,
      dangerDistanceM: _settings.dangerDistanceM,
    );
    final next = rawNext.copyWith(level: adjustedLevel);
    final sound = _alarmRule.soundFor(
      next.level,
      everConnected: next.everConnected,
      alertOnWarning: _settings.alertOnWarning,
      alertOnFault: _settings.alertOnFault,
      reAlertAfterS: _settings.reAlertAfterS,
    );
    final silenced = _alarmRule.silencedLevel != null;
    final finalStatus = next.copyWith(silenced: silenced);
    _status = finalStatus;
    notifyListeners();

    final titlePrefix =
        _settings.childLabel.trim().isEmpty ? '' : '${_settings.childLabel.trim()} — ';
    await _alarm.updateStatus(
      level: finalStatus.level,
      soundLevel: sound,
      title: '$titlePrefix${finalStatus.level.title}',
      text: finalStatus.detail,
      soundEnabled: _settings.soundEnabled,
      vibrationEnabled: _settings.vibrationEnabled,
    );

    final shouldLog = finalStatus.level != _lastLoggedLevel &&
        finalStatus.everConnected &&
        (finalStatus.level == AlertLevel.warning ||
            finalStatus.level == AlertLevel.danger ||
            finalStatus.level == AlertLevel.fault);
    if (shouldLog) {
      _lastLoggedLevel = finalStatus.level;
      final event = AlertEvent(
        level: finalStatus.level,
        detail: finalStatus.detail,
        timestamp: DateTime.now(),
        distanceM: finalStatus.distanceM,
      );
      _history = [event, ..._history].take(maxHistory).toList(growable: false);
      unawaited(_store.saveHistory(_history));
      notifyListeners();
    } else if (finalStatus.level == AlertLevel.clear) {
      _lastLoggedLevel = AlertLevel.clear;
    }
  }

  @override
  void dispose() {
    _loopActive = false;
    _streamWatchdog?.cancel();
    unawaited(_ws.disconnect());
    unawaited(_mqtt.disconnect());
    unawaited(_sse.disconnect());
    unawaited(_tcp.disconnect());
    _client.dispose();
    super.dispose();
  }
}



