import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trabcdefg/src/utils/app_clock.dart';

void main() {
  Widget ticking(ValueListenable<DateTime> listenable, void Function() onTick) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: ValueListenableBuilder<DateTime>(
        valueListenable: listenable,
        builder: (context, _, _) {
          onTick();
          return const SizedBox.shrink();
        },
      ),
    );
  }

  testWidgets('the seconds ticker runs while listened and stops once unmounted', (WidgetTester tester) async {
    int builds = 0;

    await tester.pumpWidget(ticking(AppClock.instance.seconds, () => builds++));
    final int afterMount = builds;

    await tester.pump(const Duration(seconds: 3));
    expect(builds, greaterThan(afterMount));

    await tester.pumpWidget(const SizedBox.shrink());
    final int afterUnmount = builds;

    await tester.pump(const Duration(seconds: 3));
    expect(builds, afterUnmount);
  });

  testWidgets('the minute ticker also releases its timer on unmount', (WidgetTester tester) async {
    int builds = 0;

    await tester.pumpWidget(ticking(AppClock.instance.minutes, () => builds++));
    await tester.pump(const Duration(seconds: 3));

    await tester.pumpWidget(const SizedBox.shrink());
    final int afterUnmount = builds;

    await tester.pump(const Duration(seconds: 3));
    expect(builds, afterUnmount);
  });
}
