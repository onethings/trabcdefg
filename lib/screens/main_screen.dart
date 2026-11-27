// lib/screens/main_screen.dart
// The main screen with bottom navigation to different sections: Device List, Map, and Settings.
import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trabcdefg/providers/traccar_provider.dart';
import 'package:trabcdefg/screens/device_list_screen.dart';
import 'package:trabcdefg/screens/map_screen.dart';
import 'package:trabcdefg/screens/settings/settings_screen.dart';
import 'package:trabcdefg/services/auth_session_store.dart';
import 'package:trabcdefg/services/feedback.dart';
import 'package:trabcdefg/services/map_navigation.dart';

class MainScreen extends StatefulWidget {
  final int initialTabIndex;

  const MainScreen({super.key, this.initialTabIndex = 0});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  final List<Widget> _screens = const [DeviceListScreen(), MapScreen(), SettingsScreen()];

  late final CupertinoTabController _tabController;
  MapNavigation? _mapNavigation;

  @override
  void initState() {
    super.initState();
    final int safeIndex = (widget.initialTabIndex >= 0 && widget.initialTabIndex < _screens.length) ? widget.initialTabIndex : 0;
    // 同步建立 TabController，第一幀直接渲染目標分頁，消除首屏轉圈等待
    _tabController = CupertinoTabController(initialIndex: safeIndex);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final traccarProvider = context.read<TraccarProvider>();
      traccarProvider.startServerHealthCheck();
      unawaited(_bootstrapSessionData(traccarProvider));

      _mapNavigation = context.read<MapNavigation>()..addListener(_onMapFocusRequested);
      _onMapFocusRequested();
    });
  }

  Future<void> _bootstrapSessionData(TraccarProvider traccarProvider) async {
    final sessionId = AuthSessionStore.instance.sessionId;
    if (sessionId == null || sessionId.isEmpty) return;

    if (traccarProvider.sessionId != sessionId) {
      traccarProvider.setSessionId(sessionId);
    }

    if (traccarProvider.devices.isNotEmpty) return;

    try {
      await traccarProvider.fetchInitialData().timeout(const Duration(seconds: 10));
    } catch (e) {
      debugPrint('MainScreen background initial fetch failed: $e');
      if (!mounted) return;
      if (AuthSessionStore.instance.sessionId == null) {
        FeedbackService.error('sessionExpired'.tr, context: context);
        Navigator.of(context).pushReplacementNamed('/login');
      }
    }
  }

  @override
  void dispose() {
    _mapNavigation?.removeListener(_onMapFocusRequested);
    _tabController.dispose();
    super.dispose();
  }

  void _onMapFocusRequested() {
    if (_mapNavigation?.pendingDeviceId != null) {
      _tabController.index = 1;
    }
  }

  void _onTabTapped(int index) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('last_main_tab_index', index);
  }

  @override
  Widget build(BuildContext context) {
    return CupertinoTabScaffold(
      controller: _tabController,
      tabBar: CupertinoTabBar(
        onTap: _onTabTapped,
        backgroundColor: Theme.of(context).colorScheme.surface.withValues(alpha: 0.92),
        activeColor: Theme.of(context).colorScheme.primary,
        inactiveColor: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6),
        border: Border(top: BorderSide(color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.4), width: 0.5)),
        items: [
          BottomNavigationBarItem(icon: const Icon(CupertinoIcons.list_bullet), label: 'deviceTitle'.tr),
          BottomNavigationBarItem(icon: const Icon(CupertinoIcons.map), label: 'mapTitle'.tr),
          BottomNavigationBarItem(icon: const Icon(CupertinoIcons.settings), label: 'settingsTitle'.tr),
        ],
      ),
      tabBuilder: (context, index) {
        return CupertinoTabView(builder: (context) => _screens[index]);
      },
    );
  }
}
