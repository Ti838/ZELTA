import 'package:flutter/material.dart';

import '../../../core/models/monitor_status.dart';
import '../../../core/theme/safety_colors.dart';

class HealthStrip extends StatelessWidget {
  const HealthStrip({super.key, required this.status});

  final MonitorStatus status;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sc = context.safetyColors;
    final tt = Theme.of(context).textTheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: _TelemetryCell(
                    icon: status.laptopConnected ? Icons.dns_rounded : Icons.cloud_off_rounded,
                    label: 'SERVER',
                    value: status.laptopConnected ? 'Online' : 'Offline',
                    color: status.laptopConnected ? sc.clear : cs.onSurfaceVariant,
                  ),
                ),
                Container(width: 1, height: 34, color: cs.outlineVariant),
                Expanded(
                  child: _TelemetryCell(
                    icon: status.cameraConnected
                        ? Icons.videocam_rounded
                        : Icons.videocam_off_rounded,
                    label: 'CAMERA',
                    value: status.cameraConnected ? 'Live' : 'Waiting',
                    color: status.cameraConnected ? sc.clear : cs.onSurfaceVariant,
                  ),
                ),
                Container(width: 1, height: 34, color: cs.outlineVariant),
                Expanded(
                  child: _TelemetryCell(
                    icon: Icons.speed_rounded,
                    label: 'STREAM',
                    value: status.cameraConnected
                        ? '${status.fps.toStringAsFixed(1)} fps'
                        : '-- fps',
                    color: status.cameraConnected ? cs.secondary : cs.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            if (status.serverAddress != null || status.cameraAgeS != null) ...[
              const SizedBox(height: 8),
              Divider(height: 1, color: cs.outlineVariant),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Text(
                      status.serverAddress ?? 'Local Wi-Fi',
                      overflow: TextOverflow.ellipsis,
                      style: tt.labelSmall?.copyWith(
                        color: cs.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  if (status.cameraAgeS != null)
                    Text(
                      'Age ${status.cameraAgeS!.toStringAsFixed(1)}s',
                      style: tt.labelSmall?.copyWith(
                        color: cs.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _TelemetryCell extends StatelessWidget {
  const _TelemetryCell({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13, color: color),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: tt.labelSmall?.copyWith(
                  color: cs.onSurfaceVariant,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.6,
                  fontSize: 10,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          value,
          overflow: TextOverflow.ellipsis,
          style: tt.labelLarge?.copyWith(
            color: cs.onSurface,
            fontWeight: FontWeight.w800,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}
