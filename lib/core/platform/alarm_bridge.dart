import 'package:flutter/services.dart';

import '../models/alert_level.dart';

/// Bridges Dart monitor state to the native Android foreground service & STREAM_ALARM player.
class AlarmBridge {
  AlarmBridge({
    VoidCallback? onSilenceFromNotification,
    VoidCallback? onStopFromNotification,
  }) {
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'onSilence':
          onSilenceFromNotification?.call();
        case 'onStop':
          onStopFromNotification?.call();
      }
    });
  }

  static const _channel = MethodChannel('org.zelta.guard/alarm');

  Future<void> startService() async {
    try {
      await _channel.invokeMethod('startService');
    } catch (_) {}
  }

  Future<void> updateStatus({
    required AlertLevel level,
    required AlertLevel soundLevel,
    required String title,
    required String text,
    required bool soundEnabled,
    required bool vibrationEnabled,
  }) async {
    try {
      await _channel.invokeMethod('updateStatus', {
        'level': level.wire,
        'soundLevel': soundLevel.wire,
        'title': title,
        'text': text,
        'soundEnabled': soundEnabled,
        'vibrationEnabled': vibrationEnabled,
      });
    } catch (_) {}
  }

  Future<void> stopService() async {
    try {
      await _channel.invokeMethod('stopService');
    } catch (_) {}
  }

  Future<void> silence() async {
    try {
      await _channel.invokeMethod('silence');
    } catch (_) {}
  }

  Future<void> testAlarm({
    AlertLevel level = AlertLevel.danger,
    bool soundEnabled = true,
    bool vibrationEnabled = true,
  }) async {
    try {
      await _channel.invokeMethod('testAlarm', {
        'level': level.wire,
        'soundEnabled': soundEnabled,
        'vibrationEnabled': vibrationEnabled,
      });
    } catch (_) {}
  }

  Future<bool> isVolumeLow() async {
    try {
      return await _channel.invokeMethod<bool>('isVolumeLow') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> areNotificationsEnabled() async {
    try {
      return await _channel.invokeMethod<bool>('areNotificationsEnabled') ?? true;
    } catch (_) {
      return true;
    }
  }

  Future<void> openNotificationSettings() async {
    try {
      await _channel.invokeMethod('openNotificationSettings');
    } catch (_) {}
  }

  Future<bool> canUseFullScreenIntent() async {
    try {
      return await _channel.invokeMethod<bool>('canUseFullScreenIntent') ?? true;
    } catch (_) {
      return true;
    }
  }

  Future<void> openFullScreenIntentSettings() async {
    try {
      await _channel.invokeMethod('openFullScreenIntentSettings');
    } catch (_) {}
  }

  Future<bool> isIgnoringBatteryOptimizations() async {
    try {
      return await _channel.invokeMethod<bool>('isIgnoringBatteryOptimizations') ?? true;
    } catch (_) {
      return true;
    }
  }

  Future<void> requestIgnoreBatteryOptimizations() async {
    try {
      await _channel.invokeMethod('requestIgnoreBatteryOptimizations');
    } catch (_) {}
  }

  Future<void> openAlarmSettings() async {
    try {
      await _channel.invokeMethod('openAlarmSettings');
    } catch (_) {}
  }
}
