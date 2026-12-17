// lib/screens/splash_screen.dart
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:provider/provider.dart';
import 'package:trabcdefg/providers/traccar_provider.dart';
import 'package:trabcdefg/services/auth_session_store.dart';
import 'package:trabcdefg/screens/history_route_screen.dart';
import 'package:trabcdefg/services/feedback.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    // Navigating from initState runs setState on the route while it is still
    // building, which throws "setState() or markNeedsBuild() called during
    // build" and can trip the Navigator's debug lock. Wait for the first frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_checkLoginStatus());
    });
  }

  Future<void> _checkLoginStatus() async {
    if (AuthSessionStore.instance.sessionId == null) {
      await AuthSessionStore.instance.load();
    }
    final jSessionId = AuthSessionStore.instance.sessionId;

    if (!mounted) return;

    if (jSessionId == null || jSessionId.isEmpty) {
      Navigator.of(context).pushReplacementNamed('/login');
      return;
    }

    final traccarProvider = context.read<TraccarProvider>();
    if (traccarProvider.sessionId != jSessionId) {
      traccarProvider.setSessionId(jSessionId);
    }

    // 已有有效 session，直接進入主畫面，資料同步改由 MainScreen 背景執行
    if (await _openMeasureScreenIfAsked()) return;
    if (!mounted) return;
    Navigator.of(context).pushReplacementNamed('/main');
    unawaited(_syncInitialDataInBackground(traccarProvider));
  }

  /// 量測用入口：`--dart-define=MEASURE_SCREEN=history` 讓啟動後直接開軌跡回放頁，
  /// 裝置與時間範圍寫進同一個 prefs 位置（回放頁自己從 prefs 讀）。沒有這個 define
  /// 時什麼都不做。之所以需要它，是 adb 的輸入注入在部分手機上被擋，無法用點擊
  /// 走到那一頁去量 `scripts/measure_cpu.sh`。
  Future<bool> _openMeasureScreenIfAsked() async {
    const String screen = String.fromEnvironment('MEASURE_SCREEN');
    if (screen != 'history') return false;
    const int deviceId = int.fromEnvironment('MEASURE_DEVICE_ID', defaultValue: 1);
    final now = DateTime.now();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('selectedDeviceId', deviceId);
    await prefs.setString('selectedDeviceName', 'measure-$deviceId');
    await prefs.setString('historyFrom', DateTime(now.year, now.month, now.day).toUtc().toIso8601String());
    await prefs.setString('historyTo', DateTime(now.year, now.month, now.day, 23, 59, 59).toUtc().toIso8601String());
    if (!mounted) return true;
    // The app's own initial route stack already has /main on top of the splash
    // by the time this frame callback runs, so replace the whole stack instead
    // of only the splash: a history screen underneath an invisible main tab
    // would be mounted but never rendered, which is not what we want to measure.
    Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(MaterialPageRoute<void>(builder: (_) => const HistoryRouteScreen()), (route) => false);
    return true;
  }

  Future<void> _syncInitialDataInBackground(TraccarProvider traccarProvider) async {
    try {
      await traccarProvider.fetchInitialData().timeout(const Duration(seconds: 10));
    } catch (e) {
      debugPrint('Background session sync failed: $e');
      if (AuthSessionStore.instance.sessionId == null) {
        FeedbackService.error('sessionExpired'.tr);
        Get.offAllNamed('/login');
      }
    }
  }

  void _retry() {
    setState(() => _errorMessage = null);
    _checkLoginStatus();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Image.asset('assets/images/logo.png', width: 180, height: 180, fit: BoxFit.contain),
            const SizedBox(height: 24),
            if (_errorMessage == null)
              const CircularProgressIndicator()
            else ...[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: Text(_errorMessage!.tr, textAlign: TextAlign.center),
              ),
              const SizedBox(height: 16),
              FilledButton(onPressed: _retry, child: Text('retry'.tr)),
            ],
          ],
        ),
      ),
    );
  }
}
