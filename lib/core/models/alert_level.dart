import 'package:flutter/material.dart';

enum AlertLevel {
  idle,
  clear,
  warning,
  danger,
  fault;

  static AlertLevel fromWire(String? raw) => switch (raw?.toUpperCase()) {
        'CLEAR' => AlertLevel.clear,
        'WARNING' => AlertLevel.warning,
        'DANGER' => AlertLevel.danger,
        'FAULT' => AlertLevel.fault,
        _ => AlertLevel.fault,
      };

  String get wire => name.toUpperCase();

  String get title => switch (this) {
        AlertLevel.idle => 'Not watching',
        AlertLevel.clear => 'No water seen',
        AlertLevel.warning => 'Warning: water in view',
        AlertLevel.danger => 'DANGER: water is close',
        AlertLevel.fault => 'Not protecting: check the child',
      };

  String get shortLabel => switch (this) {
        AlertLevel.idle => 'Idle',
        AlertLevel.clear => 'Clear',
        AlertLevel.warning => 'Warning',
        AlertLevel.danger => 'Danger',
        AlertLevel.fault => 'Fault',
      };

  IconData get icon => switch (this) {
        AlertLevel.idle => Icons.shield_outlined,
        AlertLevel.clear => Icons.verified_user_rounded,
        AlertLevel.warning => Icons.warning_amber_rounded,
        AlertLevel.danger => Icons.gpp_bad_rounded,
        AlertLevel.fault => Icons.wifi_off_rounded,
      };

  bool get isUrgent => this == AlertLevel.danger || this == AlertLevel.fault;
}
