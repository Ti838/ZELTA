import 'dart:async';
import 'dart:typed_data';

import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';

import '../core/models/app_settings.dart';
import '../core/models/monitor_status.dart';

/// Local offline MQTT v3.1.1 client (works with Mosquitto / EMQX / any LAN broker).
class MqttService {
  MqttServerClient? _client;
  StreamSubscription<List<MqttReceivedMessage<MqttMessage>>>? _sub;

  Future<bool> test(
    ServerEndpoint endpoint, {
    String username = '',
    String password = '',
  }) async {
    final c = _buildClient(endpoint, 'zelta_test_${DateTime.now().millisecondsSinceEpoch}');
    try {
      final status = await _connectRaw(c, username: username, password: password)
          .timeout(const Duration(seconds: 3));
      c.disconnect();
      return status?.state == MqttConnectionState.connected;
    } catch (_) {
      try {
        c.disconnect();
      } catch (_) {}
      return false;
    }
  }

  Future<void> connect(
    ServerEndpoint endpoint, {
    required String statusTopic,
    required String frameTopic,
    String username = '',
    String password = '',
    required void Function(MonitorStatus status) onStatus,
    required void Function(Uint8List jpeg) onFrame,
    required void Function() onDisconnected,
  }) async {
    await disconnect();
    final id = 'zelta_guard_${DateTime.now().millisecondsSinceEpoch % 100000}';
    final client = _buildClient(endpoint, id);
    client.onDisconnected = onDisconnected;
    _client = client;

    final conn = await _connectRaw(client, username: username, password: password)
        .timeout(const Duration(seconds: 4));
    if (conn?.state != MqttConnectionState.connected) {
      throw StateError('MQTT connect failed: ${conn?.state}');
    }

    final sTopic = statusTopic.trim().isEmpty ? 'zelta/status' : statusTopic.trim();
    client.subscribe(sTopic, MqttQos.atLeastOnce);

    final fTopic = frameTopic.trim();
    if (fTopic.isNotEmpty) {
      client.subscribe(fTopic, MqttQos.atMostOnce);
    }

    _sub = client.updates?.listen((messages) {
      for (final msg in messages) {
        final payload = msg.payload;
        if (payload is! MqttPublishMessage) continue;
        final bytes = payload.payload.message;
        if (fTopic.isNotEmpty && msg.topic == fTopic) {
          if (bytes.isNotEmpty) onFrame(Uint8List.fromList(bytes));
          continue;
        }
        final text = MqttPublishPayload.bytesToStringAsString(bytes);
        final parsed = MonitorStatus.fromAnyPayload(
          text,
          serverAddress: 'MQTT · ${endpoint.display}',
          now: DateTime.now(),
        );
        if (parsed != null) onStatus(parsed);
      }
    });
  }

  Future<void> disconnect() async {
    await _sub?.cancel();
    _sub = null;
    try {
      _client?.onDisconnected = null;
      _client?.disconnect();
    } catch (_) {}
    _client = null;
  }

  MqttServerClient _buildClient(ServerEndpoint endpoint, String clientId) {
    return MqttServerClient.withPort(endpoint.host, clientId, endpoint.port)
      ..logging(on: false)
      ..keepAlivePeriod = 15
      ..connectTimeoutPeriod = 3000
      ..autoReconnect = false;
  }

  Future<MqttClientConnectionStatus?> _connectRaw(
    MqttServerClient client, {
    required String username,
    required String password,
  }) {
    final msg = MqttConnectMessage().withClientIdentifier(client.clientIdentifier).startClean();
    client.connectionMessage = msg;
    if (username.trim().isNotEmpty) {
      return client.connect(username.trim(), password);
    }
    return client.connect();
  }
}

