import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../core/models/app_settings.dart';
import '../core/models/monitor_status.dart';

/// Server-Sent Events (SSE) client for GET /events (text/event-stream).
class SseClient {
  HttpClient? _client;
  StreamSubscription<String>? _sub;

  Future<bool> test(ServerEndpoint endpoint, {Duration timeout = const Duration(seconds: 2)}) async {
    final c = HttpClient()..connectionTimeout = timeout;
    try {
      final req = await c.getUrl(endpoint.eventsUri()).timeout(timeout);
      final res = await req.close().timeout(timeout);
      c.close(force: true);
      return res.statusCode == 200;
    } catch (_) {
      c.close(force: true);
      return false;
    }
  }

  Future<void> connect(
    ServerEndpoint endpoint, {
    required void Function(MonitorStatus status) onStatus,
    required void Function() onDisconnected,
  }) async {
    await disconnect();
    final c = HttpClient()..connectionTimeout = const Duration(seconds: 3);
    _client = c;
    final req = await c.getUrl(endpoint.eventsUri()).timeout(const Duration(seconds: 3));
    req.headers.set('Accept', 'text/event-stream');
    final res = await req.close().timeout(const Duration(seconds: 3));
    if (res.statusCode != 200) {
      c.close(force: true);
      throw StateError('SSE HTTP ${res.statusCode}');
    }
    _sub = res.transform(utf8.decoder).transform(const LineSplitter()).listen(
      (line) {
        if (!line.startsWith('data:')) return;
        final payload = line.substring(5).trim();
        final parsed = MonitorStatus.fromAnyPayload(
          payload,
          serverAddress: 'SSE · ${endpoint.display}',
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
      _client?.close(force: true);
    } catch (_) {}
    _client = null;
  }
}
