import 'package:flutter/material.dart';

import '../../../core/models/alert_level.dart';
import '../../../core/models/monitor_status.dart';
import '../../../core/theme/safety_colors.dart';

class SafetyBanner extends StatelessWidget {
  const SafetyBanner({super.key, required this.status});

  final MonitorStatus status;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sc = context.safetyColors;
    final tt = Theme.of(context).textTheme;
    final disableAnim = MediaQuery.disableAnimationsOf(context);

    final connecting = status.isWatching &&
        status.level == AlertLevel.fault &&
        !status.everConnected;

    final (Color bg, Color fg, Color accent, IconData icon, String title) =
        switch (connecting ? AlertLevel.idle : status.level) {
      AlertLevel.idle => (
          cs.surfaceContainerLow,
          cs.onSurface,
          cs.outline,
          connecting ? Icons.radar_rounded : Icons.shield_outlined,
          connecting ? 'Connecting' : AlertLevel.idle.title,
        ),
      AlertLevel.clear => (
          sc.clearContainer,
          sc.onClearContainer,
          sc.clear,
          AlertLevel.clear.icon,
          AlertLevel.clear.title,
        ),
      AlertLevel.warning => (
          sc.warningContainer,
          sc.onWarningContainer,
          sc.warning,
          AlertLevel.warning.icon,
          AlertLevel.warning.title,
        ),
      AlertLevel.danger => (
          sc.danger,
          sc.onDanger,
          sc.onDanger,
          AlertLevel.danger.icon,
          AlertLevel.danger.title,
        ),
      AlertLevel.fault => (
          sc.faultContainer,
          sc.onFaultContainer,
          sc.fault,
          AlertLevel.fault.icon,
          AlertLevel.fault.title,
        ),
    };

    final timeLabel = status.updatedAt != null ? _formatTime(status.updatedAt!) : null;

    return Semantics(
      liveRegion: true,
      container: true,
      label: '$title. ${status.detail}',
      child: AnimatedContainer(
        duration: disableAnim ? Duration.zero : const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: status.level == AlertLevel.idle || connecting
                ? cs.outlineVariant
                : accent.withValues(alpha: status.level == AlertLevel.danger ? 0.35 : 0.45),
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: status.level == AlertLevel.danger
                    ? fg.withValues(alpha: 0.16)
                    : accent.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(
                icon,
                color: status.level == AlertLevel.danger ? fg : accent,
                size: 26,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          style: tt.titleLarge?.copyWith(
                            color: fg,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.4,
                            height: 1.1,
                          ),
                        ),
                      ),
                      if (timeLabel != null) ...[
                        const SizedBox(width: 8),
                        Text(
                          timeLabel,
                          style: tt.labelSmall?.copyWith(
                            color: fg.withValues(alpha: 0.68),
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    status.detail,
                    style: tt.bodyMedium?.copyWith(
                      color: fg.withValues(alpha: 0.88),
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  if (status.silenced &&
                      status.level != AlertLevel.clear &&
                      status.level != AlertLevel.idle) ...[
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: fg.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        'Silenced until level changes',
                        style: tt.labelSmall?.copyWith(
                          color: fg,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _formatTime(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    final s = dt.second.toString().padLeft(2, '0');
    return '$h:$m:$s';
  }
}
