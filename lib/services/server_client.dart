import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../core/models/app_settings.dart';
import '../core/models/monitor_status.dart';

class ServerClient {
  ServerClient({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  Future<MonitorStatus> fetchStatus(
    ServerEndpoint endpoint, {
    Duration timeout = const Duration(milliseconds: 1200),
  }) async {
    final res = await _client.get(endpoint.statusUri()).timeout(timeout);
    if (res.statusCode != 200) {
      throw StateError('Server returned HTTP ${res.statusCode}');
    }
    final json = jsonDecode(res.body) as Map<String, dynamic>;
    return MonitorStatus.fromJson(
      json,
      serverAddress: endpoint.display,
      now: DateTime.now(),
    );
  }

  Future<Uint8List?> fetchSnapshot(
    ServerEndpoint endpoint, {
    Duration timeout = const Duration(milliseconds: 1500),
  }) async {
    try {
      final res = await _client.get(endpoint.frameUri()).timeout(timeout);
      if (res.statusCode == 200 && res.bodyBytes.isNotEmpty) {
        return res.bodyBytes;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<bool> pushDangerDistance(
    ServerEndpoint endpoint,
    double dangerDistanceM, {
    Duration timeout = const Duration(milliseconds: 1800),
  }) async {
    try {
      final res = await _client
          .post(
            endpoint.configUri(),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({'danger_distance_m': dangerDistanceM}),
          )
          .timeout(timeout);
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (_) {
      return false;
    }
  }

  void dispose() => _client.close();
}
