import 'package:flutter/material.dart';

import '../../core/models/alert_level.dart';
import '../../core/models/app_settings.dart';
import '../../services/monitor_controller.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.controller});

  final MonitorController controller;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _labelCtrl;
  late final TextEditingController _addressCtrl;
  late final TextEditingController _wsPathCtrl;
  late final TextEditingController _mqttTopicCtrl;
  late final TextEditingController _mqttFrameTopicCtrl;
  late final TextEditingController _mqttUserCtrl;
  late final TextEditingController _mqttPassCtrl;
  late final TextEditingController _portCtrl;
  late ConnectionMode _mode;
  late double _dangerDistance;
  late int _pollMs;
  late int _faultS;
  late int _reAlertS;
  late bool _snapshotEnabled;
  late bool _soundEnabled;
  late bool _vibrationEnabled;
  late bool _alertOnWarning;
  late bool _alertOnFault;
  bool _testingConn = false;
  bool _saving = false;
  bool _notifOk = true;
  bool _fsiOk = true;
  bool _batteryOk = true;
  String? _connResult;

  @override
  void initState() {
    super.initState();
    final s = widget.controller.settings;
    _mode = s.connectionMode;
    _labelCtrl = TextEditingController(text: s.childLabel);
    _addressCtrl = TextEditingController(text: s.laptopAddress);
    _wsPathCtrl = TextEditingController(text: s.wsPath);
    _mqttTopicCtrl = TextEditingController(text: s.mqttTopic);
    _mqttFrameTopicCtrl = TextEditingController(text: s.mqttFrameTopic);
    _mqttUserCtrl = TextEditingController(text: s.mqttUsername);
    _mqttPassCtrl = TextEditingController(text: s.mqttPassword);
    _portCtrl = TextEditingController(text: s.beaconPort.toString());
    _dangerDistance = s.dangerDistanceM;
    _pollMs = s.pollingIntervalMs;
    _faultS = s.faultTimeoutS;
    _reAlertS = s.reAlertAfterS;
    _snapshotEnabled = s.snapshotEnabled;
    _soundEnabled = s.soundEnabled;
    _vibrationEnabled = s.vibrationEnabled;
    _alertOnWarning = s.alertOnWarning;
    _alertOnFault = s.alertOnFault;
    _checkPermissions();
  }

  Future<void> _checkPermissions() async {
    final notif = await widget.controller.areNotificationsEnabled();
    final fsi = await widget.controller.canUseFullScreenIntent();
    final bat = await widget.controller.isIgnoringBatteryOptimizations();
    if (mounted) {
      setState(() {
        _notifOk = notif;
        _fsiOk = fsi;
        _batteryOk = bat;
      });
    }
  }

  @override
  void dispose() {
    for (final c in [
      _labelCtrl,
      _addressCtrl,
      _wsPathCtrl,
      _mqttTopicCtrl,
      _mqttFrameTopicCtrl,
      _mqttUserCtrl,
      _mqttPassCtrl,
      _portCtrl,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final lastFound = widget.controller.settings.lastDiscoveredAddress;
        final hint = '192.168.1.50:${_mode.defaultPort}';
        final helper = switch (_mode) {
          ConnectionMode.http => 'Leave empty to auto-discover on local Wi-Fi',
          ConnectionMode.websocket => 'Instant push via ws://IP:PORT/ws',
          ConnectionMode.mqtt => 'Built-in MQTT broker (default port 1883)',
          ConnectionMode.sse => 'One-way instant HTTP stream (/events)',
          ConnectionMode.tcp => 'Lowest-latency raw TCP JSON stream (:9000)',
        };

        return SafeArea(
          child: Form(
            key: _formKey,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 36),
              children: [
                _sectionTitle(context, 'Connection Mode & IP'),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final m in ConnectionMode.values)
                              ChoiceChip(
                                label: Text(m.label),
                                selected: _mode == m,
                                onSelected: (_) => setState(() {
                                  _mode = m;
                                  _connResult = null;
                                }),
                              ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _labelCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Zone / Child label (optional)',
                            hintText: 'e.g. Rooftop, Yard',
                            prefixIcon: Icon(Icons.label_outline_rounded),
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _addressCtrl,
                          keyboardType: TextInputType.url,
                          decoration: InputDecoration(
                            labelText: _mode == ConnectionMode.mqtt
                                ? 'MQTT Broker IP'
                                : 'Server IP${_mode == ConnectionMode.http ? " (optional)" : ""}',
                            hintText: hint,
                            helperText: helper,
                            prefixIcon: const Icon(Icons.lan_outlined),
                          ),
                          validator: (v) {
                            final t = (v ?? '').trim();
                            if (t.isEmpty) {
                              return _mode == ConnectionMode.http ? null : 'Enter the server IP';
                            }
                            return ServerEndpoint.tryParse(t, defaultPort: _mode.defaultPort) == null
                                ? 'Enter a valid IP or host:port'
                                : null;
                          },
                        ),
                        if (_mode == ConnectionMode.websocket) ...[
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _wsPathCtrl,
                            decoration: const InputDecoration(
                              labelText: 'WebSocket path',
                              hintText: '/ws',
                              prefixIcon: Icon(Icons.route_outlined),
                            ),
                          ),
                        ],
                        if (_mode == ConnectionMode.mqtt) ...[
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _mqttTopicCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Status topic',
                              hintText: 'zelta/status',
                              helperText: 'JSON or plain DANGER / WARNING / CLEAR',
                              prefixIcon: Icon(Icons.topic_outlined),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _mqttFrameTopicCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Snapshot JPEG topic (optional)',
                              hintText: 'zelta/frame',
                              prefixIcon: Icon(Icons.image_outlined),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _mqttUserCtrl,
                            decoration: const InputDecoration(
                              labelText: 'MQTT username (optional)',
                              prefixIcon: Icon(Icons.person_outline_rounded),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _mqttPassCtrl,
                            obscureText: true,
                            decoration: const InputDecoration(
                              labelText: 'MQTT password (optional)',
                              prefixIcon: Icon(Icons.lock_outline_rounded),
                            ),
                          ),
                        ],
                        if (_mode == ConnectionMode.http && lastFound.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text('Last found: $lastFound', style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                        ],
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          onPressed: _testingConn ? null : _runConnectionTest,
                          icon: _testingConn
                              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                              : const Icon(Icons.wifi_find_rounded),
                          label: Text(_testingConn ? 'Testing...' : 'Test ${_mode.label} Connection'),
                        ),
                        if (_connResult != null) ...[
                          const SizedBox(height: 8),
                          Text(_connResult!, style: tt.bodySmall),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                _sectionTitle(context, 'Safety Threshold'),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Flexible(child: Text('Danger distance', style: tt.titleSmall, overflow: TextOverflow.ellipsis)),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(color: cs.primaryContainer, borderRadius: BorderRadius.circular(100)),
                              child: Text(
                                '${_dangerDistance.toStringAsFixed(1)} m',
                                style: tt.labelLarge?.copyWith(
                                  color: cs.onPrimaryContainer,
                                  fontWeight: FontWeight.w700,
                                  fontFeatures: const [FontFeature.tabularFigures()],
                                ),
                              ),
                            ),
                          ],
                        ),
                        Slider(
                          value: _dangerDistance,
                          min: 0.5,
                          max: 10.0,
                          divisions: 19,
                          label: '${_dangerDistance.toStringAsFixed(1)} m',
                          onChanged: (v) => setState(() => _dangerDistance = v),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                _sectionTitle(context, 'Alarm & Reliability'),
                Card(
                  child: Column(
                    children: [
                      SwitchListTile(
                        secondary: const Icon(Icons.volume_up_outlined),
                        title: const Text('Alarm sound'),
                        subtitle: const Text('Cuts through silent mode (ALARM stream)'),
                        value: _soundEnabled,
                        onChanged: (v) => setState(() => _soundEnabled = v),
                      ),
                      Divider(height: 1, color: cs.outlineVariant),
                      SwitchListTile(
                        secondary: const Icon(Icons.vibration_rounded),
                        title: const Text('Vibration'),
                        value: _vibrationEnabled,
                        onChanged: (v) => setState(() => _vibrationEnabled = v),
                      ),
                      Divider(height: 1, color: cs.outlineVariant),
                      SwitchListTile(
                        secondary: const Icon(Icons.warning_amber_rounded),
                        title: const Text('Beep on Warning'),
                        value: _alertOnWarning,
                        onChanged: (v) => setState(() => _alertOnWarning = v),
                      ),
                      Divider(height: 1, color: cs.outlineVariant),
                      SwitchListTile(
                        secondary: const Icon(Icons.wifi_off_rounded),
                        title: const Text('Alert on Fault / Disconnect'),
                        value: _alertOnFault,
                        onChanged: (v) => setState(() => _alertOnFault = v),
                      ),
                      Divider(height: 1, color: cs.outlineVariant),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Auto re-alert after Silence', style: tt.titleSmall),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              children: [
                                for (final opt in const [(0, 'Off'), (30, '30s'), (60, '60s'), (120, '2m')])
                                  ChoiceChip(
                                    label: Text(opt.$2),
                                    selected: _reAlertS == opt.$1,
                                    onSelected: (_) => setState(() => _reAlertS = opt.$1),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      Divider(height: 1, color: cs.outlineVariant),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                        child: Row(
                          children: [
                            Expanded(
                              child: OutlinedButton(
                                onPressed: () => widget.controller.testAlarm(AlertLevel.warning),
                                child: const FittedBox(fit: BoxFit.scaleDown, child: Text('Warning', maxLines: 1)),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: FilledButton.tonal(
                                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                                onPressed: () => widget.controller.testAlarm(AlertLevel.danger),
                                child: const FittedBox(fit: BoxFit.scaleDown, child: Text('Danger', maxLines: 1)),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: OutlinedButton(
                                onPressed: () => widget.controller.testAlarm(AlertLevel.fault),
                                child: const FittedBox(fit: BoxFit.scaleDown, child: Text('Fault', maxLines: 1)),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Divider(height: 1, color: cs.outlineVariant),
                      ListTile(
                        leading: Icon(_notifOk ? Icons.notifications_active_outlined : Icons.notifications_off_outlined),
                        title: const Text('Notifications'),
                        subtitle: Text(_notifOk ? 'Allowed' : 'Tap to allow notifications'),
                        trailing: _notifOk
                            ? const Icon(Icons.check_circle_rounded, color: Colors.green)
                            : const Icon(Icons.chevron_right_rounded),
                        onTap: () async {
                          await widget.controller.openNotificationSettings();
                          await Future<void>.delayed(const Duration(milliseconds: 600));
                          await _checkPermissions();
                        },
                      ),
                      Divider(height: 1, color: cs.outlineVariant),
                      ListTile(
                        leading: Icon(_fsiOk ? Icons.screen_lock_portrait_rounded : Icons.phonelink_lock_rounded),
                        title: const Text('Lock-screen danger wake'),
                        subtitle: Text(_fsiOk ? 'Allowed over lock screen' : 'Tap to enable full-screen alerts'),
                        trailing: _fsiOk
                            ? const Icon(Icons.check_circle_rounded, color: Colors.green)
                            : const Icon(Icons.chevron_right_rounded),
                        onTap: () async {
                          await widget.controller.openFullScreenIntentSettings();
                          await Future<void>.delayed(const Duration(milliseconds: 600));
                          await _checkPermissions();
                        },
                      ),
                      Divider(height: 1, color: cs.outlineVariant),
                      ListTile(
                        leading: Icon(_batteryOk ? Icons.verified_outlined : Icons.battery_alert_rounded),
                        title: const Text('Background protection'),
                        subtitle: Text(_batteryOk ? 'Allowed with screen off' : 'Tap to exempt from battery limits'),
                        trailing: _batteryOk
                            ? const Icon(Icons.check_circle_rounded, color: Colors.green)
                            : const Icon(Icons.chevron_right_rounded),
                        onTap: () async {
                          await widget.controller.requestIgnoreBatteryOptimizations();
                          await Future<void>.delayed(const Duration(milliseconds: 600));
                          await _checkPermissions();
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                _sectionTitle(context, 'Offline Demo / Test Mode'),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final level in const [AlertLevel.clear, AlertLevel.warning, AlertLevel.danger, AlertLevel.fault])
                          ActionChip(
                            avatar: Icon(level.icon, size: 16),
                            label: Text(level.shortLabel),
                            onPressed: () => widget.controller.simulate(level),
                          ),
                        ActionChip(
                          avatar: const Icon(Icons.stop_circle_outlined, size: 16),
                          label: const Text('Stop Demo'),
                          onPressed: () => widget.controller.simulate(null),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Card(
                  clipBehavior: Clip.antiAlias,
                  child: ExpansionTile(
                    leading: const Icon(Icons.tune_rounded),
                    title: const Text('Advanced Options'),
                    children: [
                      SwitchListTile(
                        title: const Text('Live snapshot preview'),
                        value: _snapshotEnabled,
                        onChanged: (v) => setState(() => _snapshotEnabled = v),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('HTTP polling interval', style: tt.labelLarge),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 8,
                              children: [
                                for (final ms in const [250, 350, 500, 1000])
                                  ChoiceChip(
                                    label: Text(ms >= 1000 ? '1s' : '${ms}ms'),
                                    selected: _pollMs == ms,
                                    onSelected: (_) => setState(() => _pollMs = ms),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Text('Disconnect fault timeout', style: tt.labelLarge),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 8,
                              children: [
                                for (final s in const [2, 3, 5, 10])
                                  ChoiceChip(
                                    label: Text('${s}s'),
                                    selected: _faultS == s,
                                    onSelected: (_) => setState(() => _faultS = s),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            TextFormField(
                              controller: _portCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(labelText: 'UDP beacon port', hintText: '47800'),
                              validator: (v) {
                                final p = int.tryParse((v ?? '').trim());
                                return (p == null || p < 1024 || p > 65535) ? 'Port 1024–65535' : null;
                              },
                            ),
                            const SizedBox(height: 8),
                            TextButton.icon(
                              onPressed: _resetDefaults,
                              icon: const Icon(Icons.restore_rounded),
                              label: const Text('Reset to defaults'),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                _sectionTitle(context, 'Appearance'),
                SegmentedButton<ThemeMode>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: ThemeMode.dark, icon: Icon(Icons.dark_mode_outlined), label: FittedBox(fit: BoxFit.scaleDown, child: Text('Dark', maxLines: 1))),
                    ButtonSegment(value: ThemeMode.system, icon: Icon(Icons.brightness_auto_outlined), label: FittedBox(fit: BoxFit.scaleDown, child: Text('System', maxLines: 1))),
                    ButtonSegment(value: ThemeMode.light, icon: Icon(Icons.light_mode_outlined), label: FittedBox(fit: BoxFit.scaleDown, child: Text('Light', maxLines: 1))),
                  ],
                  selected: {widget.controller.settings.themeMode},
                  onSelectionChanged: (s) => widget.controller.setThemeMode(s.first),
                ),
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed: _saving ? null : _save,
                  icon: _saving
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.save_rounded),
                  label: Text(_saving ? 'Saving...' : 'Save Settings'),
                ),
                const SizedBox(height: 16),
                Text(
                  'Zelta is an extra layer of protection. It never replaces an adult watching.',
                  style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _sectionTitle(BuildContext context, String text) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(
          text,
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: Theme.of(context).colorScheme.primary,
                fontWeight: FontWeight.w700,
              ),
        ),
      );

  Future<void> _resetDefaults() async {
    await widget.controller.resetDefaults();
    if (!mounted) return;
    setState(() {
      _mode = ConnectionMode.http;
      _labelCtrl.text = '';
      _addressCtrl.text = '';
      _wsPathCtrl.text = '/ws';
      _mqttTopicCtrl.text = 'zelta/status';
      _mqttFrameTopicCtrl.text = 'zelta/frame';
      _mqttUserCtrl.text = '';
      _mqttPassCtrl.text = '';
      _portCtrl.text = '47800';
      _dangerDistance = 2.0;
      _pollMs = 350;
      _faultS = 3;
      _reAlertS = 0;
      _snapshotEnabled = true;
      _soundEnabled = true;
      _vibrationEnabled = true;
      _alertOnWarning = true;
      _alertOnFault = true;
    });
  }

  Future<void> _runConnectionTest() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _testingConn = true;
      _connResult = null;
    });
    final message = await widget.controller.testConnection(
      _addressCtrl.text,
      mode: _mode,
      wsPath: _wsPathCtrl.text,
      mqttUser: _mqttUserCtrl.text,
      mqttPass: _mqttPassCtrl.text,
    );
    if (!mounted) return;
    setState(() {
      _testingConn = false;
      _connResult = message;
    });
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _saving = true);
    final next = widget.controller.settings.copyWith(
      childLabel: _labelCtrl.text.trim(),
      connectionMode: _mode,
      laptopAddress: _addressCtrl.text.trim(),
      wsPath: _wsPathCtrl.text.trim().isEmpty ? '/ws' : _wsPathCtrl.text.trim(),
      mqttTopic: _mqttTopicCtrl.text.trim().isEmpty ? 'zelta/status' : _mqttTopicCtrl.text.trim(),
      mqttFrameTopic: _mqttFrameTopicCtrl.text.trim(),
      mqttUsername: _mqttUserCtrl.text.trim(),
      mqttPassword: _mqttPassCtrl.text,
      beaconPort: int.parse(_portCtrl.text.trim()),
      pollingIntervalMs: _pollMs,
      faultTimeoutS: _faultS,
      dangerDistanceM: _dangerDistance,
      snapshotEnabled: _snapshotEnabled,
      soundEnabled: _soundEnabled,
      vibrationEnabled: _vibrationEnabled,
      alertOnWarning: _alertOnWarning,
      alertOnFault: _alertOnFault,
      reAlertAfterS: _reAlertS,
    );
    final synced = await widget.controller.saveSettings(next);
    if (!mounted) return;
    setState(() => _saving = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(synced ? 'Settings saved (${_mode.label} mode)' : 'Saved on phone')),
    );
  }
}


