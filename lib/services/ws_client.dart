import 'dart:async';
import 'dart:io';

import '../core/models/app_settings.dart';
import '../core/models/monitor_status.dart';

/// Real-time push WebSocket client (zero extra packages, built into dart:io).
class WsClient {
  WebSocket? _socket;
  StreamSubscription<dynamic>? _sub;

  Future<bool> test(
    ServerEndpoint endpoint,
    String path, {
    Duration timeout = const Duration(seconds: 2),
  }) async {
    try {
      final ws = await WebSocket.connect(endpoint.wsUri(path).toString()).timeout(timeout);
      await ws.close();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> connect(
    ServerEndpoint endpoint,
    String path, {
    required void Function(MonitorStatus status) onStatus,
    required void Function() onDisconnected,
  }) async {
    await disconnect();
    final ws = await WebSocket.connect(endpoint.wsUri(path).toString())
        .timeout(const Duration(seconds: 3));
    _socket = ws;
    _sub = ws.listen(
      (data) {
        if (data is String) {
          final parsed = MonitorStatus.fromAnyPayload(
            data,
            serverAddress: 'WS · ${endpoint.display}',
            now: DateTime.now(),
          );
          if (parsed != null) onStatus(parsed);
        }
      },
      onDone: onDisconnected,
      onError: (_) => onDisconnected(),
      cancelOnError: true,
    );
  }

  Future<void> disconnect() async {
    await _sub?.cancel();
    _sub = null;
    try {
      await _socket?.close();
    } catch (_) {}
    _socket = null;
  }
}
