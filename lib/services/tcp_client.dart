import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../core/models/app_settings.dart';
import '../core/models/monitor_status.dart';

/// Raw TCP newline-delimited JSON push client (lowest latency offline protocol).
class TcpClient {
  Socket? _socket;
  StreamSubscription<String>? _sub;

  Future<bool> test(ServerEndpoint endpoint, {Duration timeout = const Duration(seconds: 2)}) async {
    try {
      final s = await Socket.connect(endpoint.host, endpoint.port, timeout: timeout);
      s.destroy();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> connect(
    ServerEndpoint endpoint, {
    required void Function(MonitorStatus status) onStatus,
    required void Function() onDisconnected,
  }) async {
    await disconnect();
    final s = await Socket.connect(endpoint.host, endpoint.port, timeout: const Duration(seconds: 3));
    _socket = s;
    _sub = s.cast<List<int>>().transform(utf8.decoder).transform(const LineSplitter()).listen(
      (line) {
        final parsed = MonitorStatus.fromAnyPayload(
          line,
          serverAddress: 'TCP · ${endpoint.display}',
          now: DateTime.now(),
        );
        if (parsed != null) onStatus(parsed);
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
      _socket?.destroy();
    } catch (_) {}
    _socket = null;
  }
}
