import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../core/models/app_settings.dart';

/// Listens for the laptop server UDP beacon on port 47800: {"app":"zelta","port":8000}.
class DiscoveryService {
  DiscoveryService({this.beaconPort = 47800});

  final int beaconPort;

  Future<ServerEndpoint?> discover({Duration timeout = const Duration(milliseconds: 1800)}) async {
    RawDatagramSocket? socket;
    try {
      socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        beaconPort,
        reuseAddress: true,
      );
      final completer = Completer<ServerEndpoint?>();
      final timer = Timer(timeout, () {
        if (!completer.isCompleted) completer.complete(null);
      });
      final sub = socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        final dg = socket?.receive();
        if (dg == null) return;
        final endpoint = parseBeacon(dg.data, dg.address.address);
        if (endpoint != null && !completer.isCompleted) {
          timer.cancel();
          completer.complete(endpoint);
        }
      });
      final found = await completer.future;
      await sub.cancel();
      timer.cancel();
      return found;
    } catch (_) {
      return null;
    } finally {
      socket?.close();
    }
  }

  static ServerEndpoint? parseBeacon(List<int> bytes, String senderIp) {
    try {
      final raw = jsonDecode(utf8.decode(bytes));
      if (raw is! Map<String, dynamic>) return null;
      if (raw['app'] != 'zelta') return null;
      final port = (raw['port'] as num?)?.toInt() ?? 8000;
      if (port < 1 || port > 65535) return null;
      return ServerEndpoint(senderIp, port);
    } catch (_) {
      return null;
    }
  }
}
