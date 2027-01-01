import 'package:flutter/material.dart';

import '../../core/models/alert_level.dart';
import '../../core/theme/safety_colors.dart';
import '../../services/monitor_controller.dart';
import 'widgets/health_strip.dart';
import 'widgets/safety_banner.dart';
import 'widgets/setup_checklist_sheet.dart';
import 'widgets/snapshot_viewer.dart';

class MonitorScreen extends StatefulWidget {
  const MonitorScreen({super.key, required this.controller, this.onOpenSettings});

  final MonitorController controller;
  final VoidCallback? onOpenSettings;

  @override
  State<MonitorScreen> createState() => _MonitorScreenState();
}

class _MonitorScreenState extends State<MonitorScreen> with WidgetsBindingObserver {
  bool _notifOk = true;
  bool _fsiOk = true;
  bool _batOk = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkReady();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkReady();
  }

  Future<void> _checkReady() async {
    final n = await widget.controller.areNotificationsEnabled();
    final f = await widget.controller.canUseFullScreenIntent();
    final b = await widget.controller.isIgnoringBatteryOptimizations();
    if (mounted) {
      setState(() {
        _notifOk = n;
        _fsiOk = f;
        _batOk = b;
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Widget? _buildNextStepStrip(BuildContext context) {
    final sc = context.safetyColors;
    final tt = Theme.of(context).textTheme;
    final s = widget.controller.settings;

    (String msg, String btn, VoidCallback action)? step;
    if (!_notifOk) {
      step = (
        'Next: Allow Notifications for alerts',
        'Allow',
        () async {
          await widget.controller.openNotificationSettings();
          await Future<void>.delayed(const Duration(milliseconds: 500));
          await _checkReady();
        },
      );
    } else if (!_fsiOk) {
      step = (
        'Next: Enable lock-screen danger wake',
        'Enable',
        () async {
          await widget.controller.openFullScreenIntentSettings();
          await Future<void>.delayed(const Duration(milliseconds: 500));
          await _checkReady();
        },
      );
    } else if (!_batOk) {
      step = (
        'Next: Allow background running',
        'Allow',
        () async {
          await widget.controller.requestIgnoreBatteryOptimizations();
          await Future<void>.delayed(const Duration(milliseconds: 500));
          await _checkReady();
        },
      );
    } else if (!SetupChecklistSheet.isConnectionReady(s)) {
      step = (
        'Next: Enter ${s.connectionMode.label} server IP',
        'Setup',
        () => widget.onOpenSettings?.call(),
      );
    }

    if (step == null) return null;
    final (msg, btn, action) = step;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: sc.warningContainer,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: sc.warning.withValues(alpha: 0.45)),
        ),
        child: Row(
          children: [
            Icon(Icons.auto_fix_high_rounded, color: sc.onWarningContainer, size: 18),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                msg,
                style: tt.labelLarge?.copyWith(
                  color: sc.onWarningContainer,
                  fontWeight: FontWeight.w700,
                ),
                overflow: TextOverflow.ellipsis,
                maxLines: 2,
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.tonal(
              style: FilledButton.styleFrom(
                minimumSize: const Size(64, 34),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                backgroundColor: sc.warning,
                foregroundColor: sc.onWarning,
              ),
              onPressed: action,
              child: Text(btn, style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sc = context.safetyColors;
    final tt = Theme.of(context).textTheme;
    final controller = widget.controller;

    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final s = controller.status;
        final nextStep = _buildNextStepStrip(context);

        return SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final isCompactHeight =
                  constraints.maxHeight < 560 || MediaQuery.textScalerOf(context).scale(14) > 17.0;
              final actionButtons = Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: FilledButton.icon(
                      style: s.isWatching
                          ? FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(56),
                              padding: const EdgeInsets.symmetric(horizontal: 12),
                              backgroundColor: cs.errorContainer,
                              foregroundColor: cs.onErrorContainer,
                            )
                          : FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(56),
                              padding: const EdgeInsets.symmetric(horizontal: 12),
                            ),
                      onPressed: s.isWatching
                          ? controller.stopWatching
                          : () async {
                              final ready = await SetupChecklistSheet.isAllReady(controller);
                              if (!context.mounted) return;
                              if (ready) {
                                await controller.startWatching();
                              } else {
                                await SetupChecklistSheet.show(
                                  context,
                                  controller: controller,
                                  onOpenSettings: widget.onOpenSettings ?? () {},
                                  onProceed: () => controller.startWatching(),
                                );
                                await _checkReady();
                              }
                            },
                      icon: Icon(s.isWatching ? Icons.stop_rounded : Icons.play_arrow_rounded),
                      label: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(s.isWatching ? 'Stop Watching' : 'Start Watching', maxLines: 1),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: FilledButton.tonalIcon(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(56),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        backgroundColor:
                            s.level == AlertLevel.danger && !s.silenced ? sc.dangerContainer : null,
                        foregroundColor:
                            s.level == AlertLevel.danger && !s.silenced ? sc.onDangerContainer : null,
                      ),
                      onPressed: s.isWatching && !s.silenced ? controller.silence : null,
                      icon: Icon(
                        s.silenced
                            ? Icons.notifications_off_rounded
                            : Icons.notifications_paused_rounded,
                      ),
                      label: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(s.silenced ? 'Silenced' : 'Silence', maxLines: 1),
                      ),
                    ),
                  ),
                ],
              );

              final volumeBanner = s.volumeLow
                  ? Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: InkWell(
                        onTap: controller.openAlarmSettings,
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          decoration: BoxDecoration(
                            color: sc.warningContainer,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: sc.warning.withValues(alpha: 0.5)),
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.volume_off_rounded, color: sc.onWarningContainer, size: 20),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'Alarm volume is low — tap to turn it up',
                                  style: tt.labelLarge?.copyWith(
                                    color: sc.onWarningContainer,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              Icon(Icons.chevron_right_rounded, color: sc.onWarningContainer),
                            ],
                          ),
                        ),
                      ),
                    )
                  : const SizedBox.shrink();

              if (isCompactHeight) {
                return SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SafetyBanner(status: s),
                      ?nextStep,
                      const SizedBox(height: 12),
                      SizedBox(
                        height: 220,
                        child: SnapshotViewer(
                          bytes: s.snapshot,
                          fps: s.fps,
                          cameraConnected: s.cameraConnected,
                          isWatching: s.isWatching,
                        ),
                      ),
                      const SizedBox(height: 12),
                      HealthStrip(status: s),
                      volumeBanner,
                      const SizedBox(height: 12),
                      actionButtons,
                    ],
                  ),
                );
              }

              return Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SafetyBanner(status: s),
                    ?nextStep,
                    const SizedBox(height: 12),
                    Expanded(
                      child: SnapshotViewer(
                        bytes: s.snapshot,
                        fps: s.fps,
                        cameraConnected: s.cameraConnected,
                        isWatching: s.isWatching,
                      ),
                    ),
                    const SizedBox(height: 12),
                    HealthStrip(status: s),
                    volumeBanner,
                    const SizedBox(height: 12),
                    actionButtons,
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }
}
