// lib/src/utils/frame_stats.dart
//
// Frame timing collection for the "is it actually smooth?" question. Every
// performance claim in this app is verified against these numbers, not against
// a feel in the hand.
//
// The aggregator is pure so the percentiles and the jank count are unit tested.
// [FrameStats] wires it to the engine for debug and profile builds; release
// builds install nothing.

import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

/// How long one rendered frame spent on the UI thread and on the GPU thread.
@immutable
class FrameSample {
  const FrameSample({required this.build, required this.raster});

  final Duration build;
  final Duration raster;

  /// The work a frame had to finish within its frame budget.
  Duration get workload => build + raster;
}

/// What a window of frame samples says about smoothness.
///
/// Percentiles are nearest-rank over the window, so a single spike does not
/// hide a systematically slow page.
@immutable
class FrameSummary {
  const FrameSummary({
    required this.count,
    required this.jankyFrames,
    required this.budgetMs,
    required this.p50BuildMs,
    required this.p95BuildMs,
    required this.p99BuildMs,
    required this.p50RasterMs,
    required this.p95RasterMs,
    required this.p99RasterMs,
  });

  final int count;
  final int jankyFrames;
  final double budgetMs;

  final double p50BuildMs;
  final double p95BuildMs;
  final double p99BuildMs;
  final double p50RasterMs;
  final double p95RasterMs;
  final double p99RasterMs;

  double get jankRatio => count == 0 ? 0 : jankyFrames / count;

  /// One line for the profile console. Prints beside a scenario label so the
  /// before/after runs stay distinguishable.
  String describe() {
    final String ratio = (jankRatio * 100).toStringAsFixed(1);
    return 'frames=$count janky=$jankyFrames ($ratio%) '
        'build p50=${p50BuildMs.toStringAsFixed(1)} p95=${p95BuildMs.toStringAsFixed(1)} p99=${p99BuildMs.toStringAsFixed(1)} '
        'raster p50=${p50RasterMs.toStringAsFixed(1)} p95=${p95RasterMs.toStringAsFixed(1)} p99=${p99RasterMs.toStringAsFixed(1)} '
        'budget=${budgetMs.toStringAsFixed(1)}ms';
  }
}

/// A rolling window of [FrameSample]s. Pure: no timers, no bindings.
class FrameStatsAggregator {
  FrameStatsAggregator({this.capacity = 240});

  /// How many of the most recent frames the summary covers.
  final int capacity;
  final List<FrameSample> _samples = <FrameSample>[];

  List<FrameSample> get samples => List.unmodifiable(_samples);

  void add(FrameSample sample) {
    if (_samples.length == capacity) _samples.removeAt(0);
    _samples.add(sample);
  }

  void clear() => _samples.clear();

  FrameSummary summary({required double budgetMs}) {
    final int count = _samples.length;
    if (count == 0) {
      return FrameSummary(
        count: 0,
        jankyFrames: 0,
        budgetMs: budgetMs,
        p50BuildMs: 0,
        p95BuildMs: 0,
        p99BuildMs: 0,
        p50RasterMs: 0,
        p95RasterMs: 0,
        p99RasterMs: 0,
      );
    }

    final int budgetMicros = (budgetMs * 1000).round();
    int janky = 0;
    for (final FrameSample sample in _samples) {
      if (sample.workload.inMicroseconds > budgetMicros) janky++;
    }

    final List<int> buildMicros = <int>[for (final FrameSample s in _samples) s.build.inMicroseconds]..sort();
    final List<int> rasterMicros = <int>[for (final FrameSample s in _samples) s.raster.inMicroseconds]..sort();

    double msAt(List<int> sorted, double fraction) => sorted[((sorted.length - 1) * fraction).floor()] / 1000.0;

    return FrameSummary(
      count: count,
      jankyFrames: janky,
      budgetMs: budgetMs,
      p50BuildMs: msAt(buildMicros, 0.50),
      p95BuildMs: msAt(buildMicros, 0.95),
      p99BuildMs: msAt(buildMicros, 0.99),
      p50RasterMs: msAt(rasterMicros, 0.50),
      p95RasterMs: msAt(rasterMicros, 0.95),
      p99RasterMs: msAt(rasterMicros, 0.99),
    );
  }
}

/// Engine-side collector, installed only outside release builds.
///
/// [install] is idempotent. With a [reportInterval] it prints a window summary
/// on that cadence, which is what a `flutter run --profile` session reads back.
class FrameStats {
  FrameStats._();

  static final FrameStats instance = FrameStats._();

  final FrameStatsAggregator aggregator = FrameStatsAggregator();

  bool _installed = false;
  Timer? _reportTimer;

  bool get isInstalled => _installed;

  void install({Duration? reportInterval}) {
    if (kReleaseMode || _installed) return;
    _installed = true;
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
    if (reportInterval != null && reportInterval > Duration.zero) {
      _reportTimer = Timer.periodic(reportInterval, (_) => logSummary());
    }
  }

  void uninstall() {
    if (!_installed) return;
    _installed = false;
    _reportTimer?.cancel();
    _reportTimer = null;
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);
  }

  /// Prints the current window and starts a fresh one.
  void logSummary() {
    if (!_installed) return;
    debugPrint('FrameStats ${aggregator.summary(budgetMs: currentBudgetMs).describe()}');
    aggregator.clear();
  }

  /// The frame interval the display is currently driving, in milliseconds.
  double get currentBudgetMs {
    double rate = 60.0;
    final dispatcher = SchedulerBinding.instance.platformDispatcher;
    if (dispatcher.displays.isNotEmpty) {
      final double reported = dispatcher.displays.first.refreshRate;
      if (reported > 0) rate = reported;
    }
    return 1000.0 / rate;
  }

  void _onTimings(List<FrameTiming> timings) {
    for (final FrameTiming timing in timings) {
      aggregator.add(FrameSample(build: timing.buildDuration, raster: timing.rasterDuration));
    }
  }
}

/// The frame interval of the current display, as the integer budget in
/// milliseconds that glass quality adaptation and frame stats compare against.
///
/// Clamped to 8..16 ms: below 8 ms is 120 Hz and there is no point asking for
/// a slower target; above 16 ms is a 60 Hz panel.
int displayFrameBudgetMs() {
  final int rounded = FrameStats.instance.currentBudgetMs.round();
  return rounded < 8 ? 8 : (rounded > 16 ? 16 : rounded);
}
