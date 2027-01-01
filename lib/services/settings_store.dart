import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/models/alert_event.dart';
import '../core/models/app_settings.dart';

class SettingsStore {
  static const _kChildLabel = 'child_label';
  static const _kMode = 'connection_mode';
  static const _kAddress = 'laptop_address';
  static const _kLastDiscovered = 'last_discovered_address';
  static const _kWsPath = 'ws_path';
  static const _kMqttTopic = 'mqtt_topic';
  static const _kMqttFrameTopic = 'mqtt_frame_topic';
  static const _kMqttUser = 'mqtt_user';
  static const _kMqttPass = 'mqtt_pass';
  static const _kBeaconPort = 'beacon_port';
  static const _kPollMs = 'polling_interval_ms';
  static const _kFaultS = 'fault_timeout_s';
  static const _kDangerM = 'danger_distance_m';
  static const _kSnapshot = 'snapshot_enabled';
  static const _kSound = 'sound_enabled';
  static const _kVibrate = 'vibration_enabled';
  static const _kAlertWarning = 'alert_on_warning';
  static const _kAlertFault = 'alert_on_fault';
  static const _kReAlertS = 're_alert_after_s';
  static const _kThemeMode = 'theme_mode';
  static const _kHistory = 'alert_history';

  Future<AppSettings> loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    final themeIndex = prefs.getInt(_kThemeMode) ?? ThemeMode.dark.index;
    final themeMode = themeIndex >= 0 && themeIndex < ThemeMode.values.length
        ? ThemeMode.values[themeIndex]
        : ThemeMode.dark;
    final modeIndex = prefs.getInt(_kMode) ?? ConnectionMode.http.index;
    final connectionMode = modeIndex >= 0 && modeIndex < ConnectionMode.values.length
        ? ConnectionMode.values[modeIndex]
        : ConnectionMode.http;
    return AppSettings(
      childLabel: prefs.getString(_kChildLabel) ?? '',
      connectionMode: connectionMode,
      laptopAddress: prefs.getString(_kAddress) ?? '',
      lastDiscoveredAddress: prefs.getString(_kLastDiscovered) ?? '',
      wsPath: prefs.getString(_kWsPath) ?? '/ws',
      mqttTopic: prefs.getString(_kMqttTopic) ?? 'zelta/status',
      mqttFrameTopic: prefs.getString(_kMqttFrameTopic) ?? 'zelta/frame',
      mqttUsername: prefs.getString(_kMqttUser) ?? '',
      mqttPassword: prefs.getString(_kMqttPass) ?? '',
      beaconPort: (prefs.getInt(_kBeaconPort) ?? 47800).clamp(1024, 65535),
      pollingIntervalMs: (prefs.getInt(_kPollMs) ?? 350).clamp(150, 5000),
      faultTimeoutS: (prefs.getInt(_kFaultS) ?? 3).clamp(1, 30),
      dangerDistanceM: (prefs.getDouble(_kDangerM) ?? 2.0).clamp(0.5, 15.0),
      snapshotEnabled: prefs.getBool(_kSnapshot) ?? true,
      soundEnabled: prefs.getBool(_kSound) ?? true,
      vibrationEnabled: prefs.getBool(_kVibrate) ?? true,
      alertOnWarning: prefs.getBool(_kAlertWarning) ?? true,
      alertOnFault: prefs.getBool(_kAlertFault) ?? true,
      reAlertAfterS: (prefs.getInt(_kReAlertS) ?? 0).clamp(0, 600),
      themeMode: themeMode,
    );
  }

  Future<void> saveSettings(AppSettings s) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kChildLabel, s.childLabel.trim());
    await prefs.setInt(_kMode, s.connectionMode.index);
    await prefs.setString(_kAddress, s.laptopAddress.trim());
    await prefs.setString(_kLastDiscovered, s.lastDiscoveredAddress.trim());
    await prefs.setString(_kWsPath, s.wsPath.trim());
    await prefs.setString(_kMqttTopic, s.mqttTopic.trim());
    await prefs.setString(_kMqttFrameTopic, s.mqttFrameTopic.trim());
    await prefs.setString(_kMqttUser, s.mqttUsername.trim());
    await prefs.setString(_kMqttPass, s.mqttPassword);
    await prefs.setInt(_kBeaconPort, s.beaconPort.clamp(1024, 65535));
    await prefs.setInt(_kPollMs, s.pollingIntervalMs.clamp(150, 5000));
    await prefs.setInt(_kFaultS, s.faultTimeoutS.clamp(1, 30));
    await prefs.setDouble(_kDangerM, s.dangerDistanceM.clamp(0.5, 15.0));
    await prefs.setBool(_kSnapshot, s.snapshotEnabled);
    await prefs.setBool(_kSound, s.soundEnabled);
    await prefs.setBool(_kVibrate, s.vibrationEnabled);
    await prefs.setBool(_kAlertWarning, s.alertOnWarning);
    await prefs.setBool(_kAlertFault, s.alertOnFault);
    await prefs.setInt(_kReAlertS, s.reAlertAfterS.clamp(0, 600));
    await prefs.setInt(_kThemeMode, s.themeMode.index);
  }

  Future<List<AlertEvent>> loadHistory() async {
    final prefs = await SharedPreferences.getInstance();
    return AlertEvent.decodeList(prefs.getString(_kHistory));
  }

  Future<void> saveHistory(List<AlertEvent> events) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kHistory, AlertEvent.encodeList(events));
  }
}
