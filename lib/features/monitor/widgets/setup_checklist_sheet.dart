import 'package:flutter/material.dart';

import '../../../core/models/app_settings.dart';
import '../../../core/theme/safety_colors.dart';
import '../../../services/monitor_controller.dart';

class SetupChecklistSheet extends StatefulWidget {
  const SetupChecklistSheet({
    super.key,
    required this.controller,
    required this.onOpenSettings,
    required this.onProceed,
  });

  final MonitorController controller;
  final VoidCallback onOpenSettings;
  final VoidCallback onProceed;

  /// Checks readiness; returns true if everything is already green.
  static Future<bool> isAllReady(MonitorController controller) async {
    final notif = await controller.areNotificationsEnabled();
    final fsi = await controller.canUseFullScreenIntent();
    final bat = await controller.isIgnoringBatteryOptimizations();
    final conn = isConnectionReady(controller.settings);
    return notif && fsi && bat && conn;
  }

  static bool isConnectionReady(AppSettings s) {
    if (s.connectionMode == ConnectionMode.http) return true; // auto-discover allowed
    return ServerEndpoint.tryParse(
          s.laptopAddress,
          defaultPort: s.connectionMode.defaultPort,
        ) !=
        null;
  }

  static Future<void> show(
    BuildContext context, {
    required MonitorController controller,
    required VoidCallback onOpenSettings,
    required VoidCallback onProceed,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) => SetupChecklistSheet(
        controller: controller,
        onOpenSettings: onOpenSettings,
        onProceed: onProceed,
      ),
    );
  }

  @override
  State<SetupChecklistSheet> createState() => _SetupChecklistSheetState();
}

class _SetupChecklistSheetState extends State<SetupChecklistSheet> {
  bool _notifOk = false;
  bool _fsiOk = false;
  bool _batOk = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final notif = await widget.controller.areNotificationsEnabled();
    final fsi = await widget.controller.canUseFullScreenIntent();
    final bat = await widget.controller.isIgnoringBatteryOptimizations();
    if (mounted) {
      setState(() {
        _notifOk = notif;
        _fsiOk = fsi;
        _batOk = bat;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sc = context.safetyColors;
    final tt = Theme.of(context).textTheme;
    final s = widget.controller.settings;
    final connOk = SetupChecklistSheet.isConnectionReady(s);
    final allReady = _notifOk && _fsiOk && _batOk && connOk;

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Before You Start',
              style: tt.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            Text(
              'Allow these permissions so Zelta can alert you even when the screen is off or locked.',
              style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              )
            else ...[
              _CheckRow(
                ok: _notifOk,
                title: 'Notifications',
                subtitle: _notifOk ? 'Ready' : 'Required for emergency alerts',
                actionLabel: 'Allow',
                okColor: sc.clear,
                warnColor: sc.warning,
                onAction: () async {
                  await widget.controller.openNotificationSettings();
                  await Future<void>.delayed(const Duration(milliseconds: 600));
                  await _refresh();
                },
              ),
              const SizedBox(height: 8),
              _CheckRow(
                ok: _fsiOk,
                title: 'Lock-screen danger wake',
                subtitle: _fsiOk ? 'Ready' : 'Lets DANGER wake a locked screen',
                actionLabel: 'Enable',
                okColor: sc.clear,
                warnColor: sc.warning,
                onAction: () async {
                  await widget.controller.openFullScreenIntentSettings();
                  await Future<void>.delayed(const Duration(milliseconds: 600));
                  await _refresh();
                },
              ),
              const SizedBox(height: 8),
              _CheckRow(
                ok: _batOk,
                title: 'Background protection',
                subtitle: _batOk ? 'Ready' : 'Prevents Android from stopping Zelta',
                actionLabel: 'Allow',
                okColor: sc.clear,
                warnColor: sc.warning,
                onAction: () async {
                  await widget.controller.requestIgnoreBatteryOptimizations();
                  await Future<void>.delayed(const Duration(milliseconds: 600));
                  await _refresh();
                },
              ),
              const SizedBox(height: 8),
              _CheckRow(
                ok: connOk,
                title: 'Server connection (${s.connectionMode.label})',
                subtitle: connOk
                    ? (s.laptopAddress.trim().isEmpty
                        ? 'Auto-discover on Wi-Fi'
                        : s.laptopAddress.trim())
                    : 'Enter the ${s.connectionMode.label} server IP',
                actionLabel: 'Setup',
                okColor: sc.clear,
                warnColor: sc.warning,
                onAction: () {
                  Navigator.of(context).pop();
                  widget.onOpenSettings();
                },
              ),
            ],
            const SizedBox(height: 18),
            FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)),
              onPressed: connOk
                  ? () {
                      Navigator.of(context).pop();
                      widget.onProceed();
                    }
                  : null,
              icon: Icon(allReady ? Icons.play_arrow_rounded : Icons.shield_outlined),
              label: Text(allReady ? 'Start Watching' : 'Start Anyway'),
            ),
            const SizedBox(height: 6),
            TextButton.icon(
              onPressed: _refresh,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('Re-check permissions'),
            ),
          ],
        ),
      ),
    );
  }
}

class _CheckRow extends StatelessWidget {
  const _CheckRow({
    required this.ok,
    required this.title,
    required this.subtitle,
    required this.actionLabel,
    required this.okColor,
    required this.warnColor,
    required this.onAction,
  });

  final bool ok;
  final String title;
  final String subtitle;
  final String actionLabel;
  final Color okColor;
  final Color warnColor;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: cs.surfaceContainer,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: ok ? okColor.withValues(alpha: 0.4) : cs.outlineVariant),
      ),
      child: Row(
        children: [
          Icon(
            ok ? Icons.check_circle_rounded : Icons.warning_amber_rounded,
            color: ok ? okColor : warnColor,
            size: 24,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                Text(subtitle, style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
              ],
            ),
          ),
          if (!ok)
            FilledButton.tonal(
              style: FilledButton.styleFrom(
                minimumSize: const Size(72, 38),
                padding: const EdgeInsets.symmetric(horizontal: 12),
              ),
              onPressed: onAction,
              child: Text(actionLabel),
            ),
        ],
      ),
    );
  }
}
