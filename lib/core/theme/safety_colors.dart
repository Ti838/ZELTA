import 'package:flutter/material.dart';

/// Typed semantic colors for Zelta safety states (neutral obsidian paired with high-contrast alerts).
@immutable
class SafetyColors extends ThemeExtension<SafetyColors> {
  const SafetyColors({
    required this.clear,
    required this.onClear,
    required this.clearContainer,
    required this.onClearContainer,
    required this.warning,
    required this.onWarning,
    required this.warningContainer,
    required this.onWarningContainer,
    required this.danger,
    required this.onDanger,
    required this.dangerContainer,
    required this.onDangerContainer,
    required this.fault,
    required this.onFault,
    required this.faultContainer,
    required this.onFaultContainer,
  });

  final Color clear;
  final Color onClear;
  final Color clearContainer;
  final Color onClearContainer;
  final Color warning;
  final Color onWarning;
  final Color warningContainer;
  final Color onWarningContainer;
  final Color danger;
  final Color onDanger;
  final Color dangerContainer;
  final Color onDangerContainer;
  final Color fault;
  final Color onFault;
  final Color faultContainer;
  final Color onFaultContainer;

  static const dark = SafetyColors(
    clear: Color(0xFF10B981),
    onClear: Color(0xFF042F1E),
    clearContainer: Color(0xFF0B241A),
    onClearContainer: Color(0xFF6EE7B7),
    warning: Color(0xFFF59E0B),
    onWarning: Color(0xFF1C1003),
    warningContainer: Color(0xFF281A07),
    onWarningContainer: Color(0xFFFCD34D),
    danger: Color(0xFFEF4444),
    onDanger: Color(0xFFFFFFFF),
    dangerContainer: Color(0xFF2A0F11),
    onDangerContainer: Color(0xFFFCA5A5),
    fault: Color(0xFFA855F7),
    onFault: Color(0xFFFFFFFF),
    faultContainer: Color(0xFF22132F),
    onFaultContainer: Color(0xFFD8B4FE),
  );

  static const light = SafetyColors(
    clear: Color(0xFF059669),
    onClear: Color(0xFFFFFFFF),
    clearContainer: Color(0xFFECFDF5),
    onClearContainer: Color(0xFF065F46),
    warning: Color(0xFFD97706),
    onWarning: Color(0xFFFFFFFF),
    warningContainer: Color(0xFFFFFBEB),
    onWarningContainer: Color(0xFF78350F),
    danger: Color(0xFFDC2626),
    onDanger: Color(0xFFFFFFFF),
    dangerContainer: Color(0xFFFEF2F2),
    onDangerContainer: Color(0xFF7F1D1D),
    fault: Color(0xFF7E22CE),
    onFault: Color(0xFFFFFFFF),
    faultContainer: Color(0xFFF5F3FF),
    onFaultContainer: Color(0xFF581C87),
  );

  @override
  SafetyColors copyWith({
    Color? clear,
    Color? onClear,
    Color? clearContainer,
    Color? onClearContainer,
    Color? warning,
    Color? onWarning,
    Color? warningContainer,
    Color? onWarningContainer,
    Color? danger,
    Color? onDanger,
    Color? dangerContainer,
    Color? onDangerContainer,
    Color? fault,
    Color? onFault,
    Color? faultContainer,
    Color? onFaultContainer,
  }) {
    return SafetyColors(
      clear: clear ?? this.clear,
      onClear: onClear ?? this.onClear,
      clearContainer: clearContainer ?? this.clearContainer,
      onClearContainer: onClearContainer ?? this.onClearContainer,
      warning: warning ?? this.warning,
      onWarning: onWarning ?? this.onWarning,
      warningContainer: warningContainer ?? this.warningContainer,
      onWarningContainer: onWarningContainer ?? this.onWarningContainer,
      danger: danger ?? this.danger,
      onDanger: onDanger ?? this.onDanger,
      dangerContainer: dangerContainer ?? this.dangerContainer,
      onDangerContainer: onDangerContainer ?? this.onDangerContainer,
      fault: fault ?? this.fault,
      onFault: onFault ?? this.onFault,
      faultContainer: faultContainer ?? this.faultContainer,
      onFaultContainer: onFaultContainer ?? this.onFaultContainer,
    );
  }

  @override
  SafetyColors lerp(covariant ThemeExtension<SafetyColors>? other, double t) {
    if (other is! SafetyColors) return this;
    return SafetyColors(
      clear: Color.lerp(clear, other.clear, t)!,
      onClear: Color.lerp(onClear, other.onClear, t)!,
      clearContainer: Color.lerp(clearContainer, other.clearContainer, t)!,
      onClearContainer: Color.lerp(onClearContainer, other.onClearContainer, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      onWarning: Color.lerp(onWarning, other.onWarning, t)!,
      warningContainer: Color.lerp(warningContainer, other.warningContainer, t)!,
      onWarningContainer: Color.lerp(onWarningContainer, other.onWarningContainer, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      onDanger: Color.lerp(onDanger, other.onDanger, t)!,
      dangerContainer: Color.lerp(dangerContainer, other.dangerContainer, t)!,
      onDangerContainer: Color.lerp(onDangerContainer, other.onDangerContainer, t)!,
      fault: Color.lerp(fault, other.fault, t)!,
      onFault: Color.lerp(onFault, other.onFault, t)!,
      faultContainer: Color.lerp(faultContainer, other.faultContainer, t)!,
      onFaultContainer: Color.lerp(onFaultContainer, other.onFaultContainer, t)!,
    );
  }
}

extension SafetyColorsX on BuildContext {
  SafetyColors get safetyColors => Theme.of(this).extension<SafetyColors>()!;
}
