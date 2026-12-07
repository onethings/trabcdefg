import 'package:flutter_test/flutter_test.dart';
import 'package:trabcdefg/src/utils/frame_stats.dart';

void main() {
  group('FrameStatsAggregator', () {
    test('an empty window reports zeros and no jank', () {
      final FrameSummary summary = FrameStatsAggregator().summary(budgetMs: 8.33);
      expect(summary.count, 0);
      expect(summary.jankyFrames, 0);
      expect(summary.jankRatio, 0);
      expect(summary.p99BuildMs, 0);
    });

    test('percentiles are nearest-rank over the window', () {
      final FrameStatsAggregator aggregator = FrameStatsAggregator(capacity: 10);
      for (int i = 1; i <= 10; i++) {
        aggregator.add(FrameSample(build: Duration(microseconds: i * 1000), raster: Duration(microseconds: i * 1000)));
      }

      final FrameSummary summary = aggregator.summary(budgetMs: 8);
      expect(summary.count, 10);
      expect(summary.p50BuildMs, 5.0);
      expect(summary.p95BuildMs, 9.0);
      expect(summary.p99BuildMs, 9.0);
      expect(summary.p50RasterMs, 5.0);
      // Workloads of 10, 11, ..., 20 ms clear the 8 ms budget: six frames.
      expect(summary.jankyFrames, 6);
      expect(summary.jankRatio, closeTo(0.6, 1e-9));
    });

    test('a sample older than the window is evicted', () {
      final FrameStatsAggregator aggregator = FrameStatsAggregator(capacity: 2);
      aggregator.add(const FrameSample(build: Duration(milliseconds: 1), raster: Duration.zero));
      aggregator.add(const FrameSample(build: Duration(milliseconds: 2), raster: Duration.zero));
      aggregator.add(const FrameSample(build: Duration(milliseconds: 3), raster: Duration.zero));

      expect(aggregator.samples.length, 2);
      expect(aggregator.samples.first.build, const Duration(milliseconds: 2));
      expect(aggregator.samples.last.build, const Duration(milliseconds: 3));
    });

    test('a frame is janky only when build plus raster exceeds the budget', () {
      final FrameStatsAggregator aggregator = FrameStatsAggregator(capacity: 3);
      aggregator.add(const FrameSample(build: Duration(milliseconds: 9), raster: Duration.zero));
      aggregator.add(const FrameSample(build: Duration.zero, raster: Duration(milliseconds: 5)));
      aggregator.add(const FrameSample(build: Duration(milliseconds: 4), raster: Duration(milliseconds: 4)));

      final FrameSummary summary = aggregator.summary(budgetMs: 1000 / 120);
      expect(summary.jankyFrames, 1);
    });

    test('describe names the window and the budget', () {
      final FrameStatsAggregator aggregator = FrameStatsAggregator(capacity: 4);
      aggregator.add(const FrameSample(build: Duration(milliseconds: 2), raster: Duration(milliseconds: 2)));
      final FrameSummary summary = aggregator.summary(budgetMs: 8.33);
      expect(summary.describe(), contains('frames=1'));
      expect(summary.describe(), contains('budget=8.3ms'));
    });
  });

  testWidgets('the display budget is a sane integer frame interval', (WidgetTester tester) async {
    final int budget = displayFrameBudgetMs();
    expect(budget, greaterThanOrEqualTo(8));
    expect(budget, lessThanOrEqualTo(16));
  });
}
