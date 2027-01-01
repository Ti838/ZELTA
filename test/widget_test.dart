import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zelta_app/core/models/alert_level.dart';
import 'package:zelta_app/core/models/app_settings.dart';
import 'package:zelta_app/core/models/monitor_status.dart';
import 'package:zelta_app/core/theme/app_theme.dart';
import 'package:zelta_app/features/history/history_screen.dart';
import 'package:zelta_app/features/monitor/monitor_screen.dart';
import 'package:zelta_app/features/monitor/widgets/safety_banner.dart';
import 'package:zelta_app/features/settings/settings_screen.dart';
import 'package:zelta_app/services/discovery_service.dart';
import 'package:zelta_app/services/monitor_controller.dart';

void main() {
  test('ServerEndpoint parses host, host:port, and rejects invalid input', () {
    expect(ServerEndpoint.tryParse('192.168.1.50')?.display, '192.168.1.50:8000');
    expect(ServerEndpoint.tryParse('http://192.168.1.50:9001/')?.display, '192.168.1.50:9001');
    expect(ServerEndpoint.tryParse(''), isNull);
    expect(ServerEndpoint.tryParse('bad host:8000'), isNull);
    expect(ServerEndpoint.tryParse('192.168.1.50:99999'), isNull);
  });

  test('DiscoveryService parses valid Zelta UDP beacon', () {
    final bytes = utf8.encode('{"app":"zelta","port":8000}');
    final ep = DiscoveryService.parseBeacon(bytes, '192.168.43.10');
    expect(ep?.display, '192.168.43.10:8000');
    expect(DiscoveryService.parseBeacon(utf8.encode('{"app":"other"}'), '1.2.3.4'), isNull);
  });

  test('AlarmRule stays quiet before first connection and re-arms on escalation', () {
    final rule = AlarmRule();
    expect(rule.soundFor(AlertLevel.fault, everConnected: false), AlertLevel.idle);
    expect(rule.soundFor(AlertLevel.fault, everConnected: true), AlertLevel.fault);

    rule.silence(AlertLevel.warning);
    expect(rule.soundFor(AlertLevel.warning, everConnected: true), AlertLevel.idle);
    expect(rule.soundFor(AlertLevel.danger, everConnected: true), AlertLevel.danger);
  });

  test('AlarmRule honors alertOnWarning, alertOnFault, and auto re-alert', () {
    final rule = AlarmRule();
    expect(
      rule.soundFor(AlertLevel.warning, everConnected: true, alertOnWarning: false),
      AlertLevel.idle,
    );
    expect(
      rule.soundFor(AlertLevel.fault, everConnected: true, alertOnFault: false),
      AlertLevel.idle,
    );

    final t0 = DateTime(2026, 12, 31, 12, 0, 0);
    rule.silence(AlertLevel.danger, now: t0);
    expect(
      rule.soundFor(
        AlertLevel.danger,
        everConnected: true,
        reAlertAfterS: 30,
        now: t0.add(const Duration(seconds: 20)),
      ),
      AlertLevel.idle,
    );
    expect(
      rule.soundFor(
        AlertLevel.danger,
        everConnected: true,
        reAlertAfterS: 30,
        now: t0.add(const Duration(seconds: 31)),
      ),
      AlertLevel.danger,
    );
  });

  test('Local danger distance slider enforces DANGER / WARNING immediately', () {
    expect(
      MonitorController.applyLocalDistanceThreshold(
        serverLevel: AlertLevel.warning,
        distanceM: 1.5,
        nearestM: 1.5,
        dangerDistanceM: 2.0,
      ),
      AlertLevel.danger,
    );
    expect(
      MonitorController.applyLocalDistanceThreshold(
        serverLevel: AlertLevel.danger,
        distanceM: 3.5,
        nearestM: 3.5,
        dangerDistanceM: 2.0,
      ),
      AlertLevel.warning,
    );
    expect(
      MonitorController.applyLocalDistanceThreshold(
        serverLevel: AlertLevel.fault,
        distanceM: 1.0,
        nearestM: 1.0,
        dangerDistanceM: 2.0,
      ),
      AlertLevel.fault,
    );
  });

  test('Fail-safe latch keeps DANGER when connection drops', () {
    expect(MonitorController.resolveFaultLevel(AlertLevel.danger), AlertLevel.danger);
    expect(MonitorController.resolveFaultLevel(AlertLevel.warning), AlertLevel.fault);
    expect(MonitorController.resolveFaultLevel(AlertLevel.clear), AlertLevel.fault);
  });

  testWidgets('SafetyBanner renders DANGER state with icon and text in Dark M3', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(Brightness.dark),
        home: Scaffold(
          body: SafetyBanner(
            status: MonitorStatus(
              level: AlertLevel.danger,
              detail: 'Water about 1.2 m away',
              everConnected: true,
              isWatching: true,
              updatedAt: DateTime(2026, 12, 31, 14, 32, 8),
            ),
          ),
        ),
      ),
    );
    expect(find.text('DANGER: water is close'), findsOneWidget);
    expect(find.text('Water about 1.2 m away'), findsOneWidget);
    expect(find.byIcon(AlertLevel.danger.icon), findsOneWidget);
  });

  Future<void> checkNoOverflow(
    WidgetTester tester, {
    required Size size,
    required double textScale,
    required Widget child,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(Brightness.dark),
        home: MediaQuery(
          data: MediaQueryData(size: size, textScaler: TextScaler.linear(textScale)),
          child: Scaffold(body: child),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  for (final cfg in const [
    ('small portrait', Size(360, 640), 1.0),
    ('small portrait 1.6x font', Size(360, 640), 1.6),
    ('landscape', Size(800, 360), 1.0),
  ]) {
    testWidgets('No overflow on MonitorScreen (${cfg.$1})', (tester) async {
      final controller = MonitorController();
      await checkNoOverflow(
        tester,
        size: cfg.$2,
        textScale: cfg.$3,
        child: MonitorScreen(controller: controller),
      );
      controller.dispose();
    });

    testWidgets('No overflow on HistoryScreen (${cfg.$1})', (tester) async {
      final controller = MonitorController();
      await checkNoOverflow(
        tester,
        size: cfg.$2,
        textScale: cfg.$3,
        child: HistoryScreen(controller: controller),
      );
      controller.dispose();
    });

    testWidgets('No overflow on SettingsScreen (${cfg.$1})', (tester) async {
      final controller = MonitorController();
      await checkNoOverflow(
        tester,
        size: cfg.$2,
        textScale: cfg.$3,
        child: SettingsScreen(controller: controller),
      );
      controller.dispose();
    });
  }
}

