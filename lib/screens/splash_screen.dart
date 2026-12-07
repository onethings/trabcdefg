// lib/screens/splash_screen.dart
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:provider/provider.dart';
import 'package:trabcdefg/providers/traccar_provider.dart';
import 'package:trabcdefg/services/auth_session_store.dart';
import 'package:trabcdefg/services/feedback.dart';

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
    Navigator.of(context).pushReplacementNamed('/main');
    unawaited(_syncInitialDataInBackground(traccarProvider));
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
