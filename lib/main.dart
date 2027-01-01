import 'package:flutter/material.dart';

import 'core/theme/app_theme.dart';
import 'features/history/history_screen.dart';
import 'features/monitor/monitor_screen.dart';
import 'features/settings/settings_screen.dart';
import 'services/monitor_controller.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ZeltaApp());
}

class ZeltaApp extends StatefulWidget {
  const ZeltaApp({super.key});

  @override
  State<ZeltaApp> createState() => _ZeltaAppState();
}

class _ZeltaAppState extends State<ZeltaApp> with WidgetsBindingObserver {
  late final MonitorController _controller;
  int _tabIndex = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller = MonitorController()..init();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final visible = state == AppLifecycleState.resumed && _tabIndex == 0;
    _controller.setSnapshotVisible(visible);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        final label = _controller.settings.childLabel.trim();
        final monitorTitle = label.isEmpty ? 'Zelta' : 'Zelta · $label';
        final titles = [monitorTitle, 'Alert History', 'Settings'];
        return MaterialApp(
          title: 'Zelta',
          debugShowCheckedModeBanner: false,
          themeMode: _controller.settings.themeMode,
          theme: AppTheme.build(Brightness.light),
          darkTheme: AppTheme.build(Brightness.dark),
          home: Scaffold(
            appBar: AppBar(
              title: Text(titles[_tabIndex], maxLines: 1, overflow: TextOverflow.ellipsis),
              actions: [
                if (_tabIndex == 0 && _controller.status.isWatching)
                  Padding(
                    padding: const EdgeInsets.only(right: 16),
                    child: Chip(
                      visualDensity: VisualDensity.compact,
                      avatar: Icon(
                        Icons.circle,
                        size: 10,
                        color: _controller.status.laptopConnected
                            ? Colors.greenAccent
                            : Colors.amber,
                      ),
                      label: Text(
                        _controller.status.serverAddress == 'DEMO MODE'
                            ? 'Demo'
                            : (_controller.status.laptopConnected ? 'Live' : 'Searching'),
                      ),
                    ),
                  ),
              ],
            ),
            body: IndexedStack(
              index: _tabIndex,
              children: [
                MonitorScreen(controller: _controller, onOpenSettings: () => setState(() => _tabIndex = 2)),
                HistoryScreen(controller: _controller),
                SettingsScreen(controller: _controller),
              ],
            ),
            bottomNavigationBar: NavigationBar(
              selectedIndex: _tabIndex,
              onDestinationSelected: (index) {
                setState(() => _tabIndex = index);
                _controller.setSnapshotVisible(index == 0);
              },
              destinations: const [
                NavigationDestination(
                  icon: Icon(Icons.shield_outlined),
                  selectedIcon: Icon(Icons.shield_rounded),
                  label: 'Monitor',
                ),
                NavigationDestination(
                  icon: Icon(Icons.history_rounded),
                  label: 'History',
                ),
                NavigationDestination(
                  icon: Icon(Icons.settings_outlined),
                  selectedIcon: Icon(Icons.settings_rounded),
                  label: 'Settings',
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}






