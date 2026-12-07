// lib/src/utils/app_clock.dart
//
// One shared ticker for every relative time on screen ("3 min ago", the ACC
// countdown). Before this file each card owned its own Timer, so a list of
// thirty cards kept thirty timers alive and paid one rebuild per second per
// card. Widgets listen to [AppClock.seconds] or [AppClock.minutes]; each ticker
// starts its Timer when the first listener arrives and cancels it when the last
// one leaves, so a page that shows no clock costs nothing.

import 'dart:async';

import 'package:flutter/foundation.dart';

/// A [ValueNotifier<DateTime>] backed by one Timer that only runs while it has
/// listeners.
class _ClockTick extends ValueNotifier<DateTime> {
  _ClockTick(this._now) : super(_now());

  final DateTime Function() _now;
  Timer? _timer;

  @override
  void addListener(VoidCallback listener) {
    super.addListener(listener);
    _timer ??= Timer.periodic(const Duration(seconds: 1), (_) => _advance());
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (!hasListeners) {
      _timer?.cancel();
      _timer = null;
    }
  }

  void _advance() {
    final DateTime next = _now();
    if (next != value) value = next;
  }
}

/// The app's shared clock.
///
/// [seconds] changes once per second and drives countdown text.
/// [minutes] changes only when the minute turns, so a status dot that depends
/// on "how long since the last fix" rebuilds once a minute, not once a frame.
class AppClock {
  AppClock._();

  static final AppClock instance = AppClock._();

  static DateTime _startOfMinute(DateTime now) => DateTime(now.year, now.month, now.day, now.hour, now.minute);

  /// Ticks every second while listened.
  final ValueNotifier<DateTime> seconds = _ClockTick(DateTime.now);

  /// Changes only when the minute changes while listened.
  final ValueNotifier<DateTime> minutes = _ClockTick(() => _startOfMinute(DateTime.now()));
}
