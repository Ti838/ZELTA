import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/models/alert_level.dart';
import '../../core/theme/safety_colors.dart';
import '../../services/monitor_controller.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key, required this.controller});

  final MonitorController controller;

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  AlertLevel? _filter;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sc = context.safetyColors;
    final tt = Theme.of(context).textTheme;

    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final all = widget.controller.history;
        final items = _filter == null ? all : all.where((e) => e.level == _filter).toList();

        return SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    FilterChip(
                      label: Text('All (${all.length})'),
                      selected: _filter == null,
                      showCheckmark: true,
                      onSelected: (_) => setState(() => _filter = null),
                    ),
                    for (final level in const [
                      AlertLevel.danger,
                      AlertLevel.warning,
                      AlertLevel.fault,
                    ])
                      FilterChip(
                        label: Text(
                          '${level.shortLabel} (${all.where((e) => e.level == level).length})',
                        ),
                        selected: _filter == level,
                        showCheckmark: true,
                        onSelected: (selected) =>
                            setState(() => _filter = selected ? level : null),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: items.isEmpty
                    ? Center(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.history_rounded, size: 48, color: cs.onSurfaceVariant),
                              const SizedBox(height: 12),
                              Text('No alerts recorded yet', style: tt.titleMedium),
                              const SizedBox(height: 4),
                              Text(
                                'Warnings, dangers, and connection faults will appear here.',
                                textAlign: TextAlign.center,
                                style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                        itemCount: items.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (context, index) {
                          final e = items[index];
                          final (Color bg, Color fg) = switch (e.level) {
                            AlertLevel.danger => (sc.dangerContainer, sc.onDangerContainer),
                            AlertLevel.warning => (sc.warningContainer, sc.onWarningContainer),
                            AlertLevel.fault => (sc.faultContainer, sc.onFaultContainer),
                            _ => (cs.surfaceContainerHigh, cs.onSurface),
                          };
                          return Card(
                            child: ListTile(
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 6,
                              ),
                              leading: Container(
                                width: 42,
                                height: 42,
                                decoration: BoxDecoration(
                                  color: bg,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Icon(e.level.icon, color: fg, size: 22),
                              ),
                              title: Text(
                                e.level.title,
                                style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                              ),
                              subtitle: Text(
                                [
                                  e.detail,
                                  if (e.distanceM != null) '${e.distanceM!.toStringAsFixed(1)} m',
                                ].join(' · '),
                              ),
                              trailing: Text(
                                _formatClock(e.timestamp),
                                style: tt.labelMedium?.copyWith(
                                  color: cs.onSurfaceVariant,
                                  fontFeatures: const [FontFeature.tabularFigures()],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
              ),
              if (all.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            await Clipboard.setData(
                              ClipboardData(text: widget.controller.exportHistoryText()),
                            );
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Alert log copied to clipboard')),
                            );
                          },
                          icon: const Icon(Icons.copy_rounded, size: 18),
                          label: const FittedBox(fit: BoxFit.scaleDown, child: Text('Copy log', maxLines: 1)),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextButton.icon(
                          onPressed: () => _confirmClear(context),
                          icon: const Icon(Icons.delete_outline_rounded, size: 18),
                          label: const FittedBox(fit: BoxFit.scaleDown, child: Text('Clear history', maxLines: 1)),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _confirmClear(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Clear alert history?'),
        content: const Text(
          'This removes all saved warning, danger, and fault logs from this phone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(88, 44)),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await widget.controller.clearHistory();
    }
  }

  String _formatClock(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    final s = dt.second.toString().padLeft(2, '0');
    return '$h:$m:$s';
  }
}

