// The repeat-pass contract, on synthetic tracks whose geometry is known to the
// metre. Each group pins one of the rules that decide whether a later pass over
// old road is drawn in the other colour: distance, travel gap, heading, and run
// length.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:trabcdefg/features/route_overlap/route_overlap.dart';

const double _lat = 25.033;
const double _metresPerDegreeLat = 110574.0;
final double _metresPerDegreeLng = 111320.0 * math.cos(_lat * math.pi / 180);

Float64List _pack(List<List<double>> lngLat) {
  final Float64List packed = Float64List(lngLat.length * 2);
  for (var i = 0; i < lngLat.length; i++) {
    packed[i * 2] = lngLat[i][0];
    packed[i * 2 + 1] = lngLat[i][1];
  }
  return packed;
}

/// A straight leg, sampled every [step] metres and offset by [drift] metres to
/// the north, which is how far a second pass over the same street reports away
/// from the first.
List<List<double>> _leg(double metresEast, double metresNorth, {double step = 25, double drift = 0, double latitude = _lat}) {
  final int samples = math.max(1, (math.max(metresEast.abs(), metresNorth.abs()) / step).ceil());
  return <List<double>>[
    for (var i = 0; i <= samples; i++) <double>[121.5 + (metresEast * i / samples) / _metresPerDegreeLng, latitude + (metresNorth * i / samples + drift) / _metresPerDegreeLat],
  ];
}

int _repeatCount(Uint8List passCount, [int from = 0, int? to]) {
  final int end = to ?? passCount.length;
  var repeats = 0;
  for (var i = from; i < end; i++) {
    if (passCount[i] >= 2) repeats++;
  }
  return repeats;
}

OverlapResult _classify(List<List<double>> track, {OverlapConfig config = const OverlapConfig()}) {
  return RouteOverlap.classify(_pack(track), config: config);
}

void main() {
  group('the same road twice', () {
    test('driving out and back over the same street marks the return', () {
      final List<List<double>> out = _leg(400, 0, step: 5);
      final List<List<double>> back = out.reversed.toList();
      final OverlapResult result = _classify(<List<double>>[...out, ...back.skip(1)]);

      expect(_repeatCount(result.passCount, 0, out.length), 0, reason: 'the first pass is first');
      expect(_repeatCount(result.passCount, out.length), greaterThan((back.length - 1) * 0.8), reason: 'the return trip is a repeat');
      expect(result.highestPass, greaterThanOrEqualTo(2));
    });

    test('a third pass reports the third pass number', () {
      final List<List<double>> out = _leg(1200, 0, step: 25);
      final List<List<double>> back = out.reversed.toList();
      final OverlapResult result = _classify(<List<double>>[...out, ...back.skip(1), ...out.skip(1)]);

      expect(result.highestPass, 3, reason: 'the third run over the street is the third pass');
      final int thirdPass = _repeatCount(result.passCount, out.length + back.length - 1);
      expect(thirdPass, greaterThan((out.length - 1) * 0.8));
    });

    test('two laps of a block mark the second lap', () {
      final List<List<double>> first = <List<double>>[
        ..._leg(2000, 0, step: 250),
        ..._leg(0, 1200, step: 250).skip(1),
        ..._leg(-2000, 0, step: 250).skip(1),
        ..._leg(0, -1200, step: 250).skip(1),
      ];
      final OverlapResult result = _classify(<List<double>>[...first, ...first.skip(1)]);

      expect(_repeatCount(result.passCount, first.length), greaterThan((first.length - 1) * 0.9), reason: 'the second lap is a repeat');
    });

    test('a track shorter than the sample gap is never a repeat of itself', () {
      final OverlapResult result = _classify(_leg(60, 0, step: 5));
      expect(result.highestPass, 1);
    });
  });

  // A real tracker reports every few hundred metres while the vehicle moves, not
  // every few metres. A classifier that only works on dense samples is what left
  // the history screen partly in the first-pass colour.
  group('a real tracker reports every few hundred metres', () {
    for (final double spacing in <double>[150, 250, 300, 500]) {
      test('the return of an out-and-back at ${spacing.toInt()} m is a repeat', () {
        final List<List<double>> out = _leg(3000, 0, step: spacing);
        final List<List<double>> back = out.reversed.toList();
        final OverlapResult result = _classify(<List<double>>[...out, ...back.skip(1)]);

        expect(_repeatCount(result.passCount, out.length), greaterThan((back.length - 1) * 0.8));
      });
    }

    test('a loop that comes back along the same street marks the second run', () {
      final List<List<double>> out = _leg(2500, 0, step: 250);
      final List<List<double>> back = out.reversed.toList();
      final List<List<double>> again = _leg(1800, 0, step: 250);
      final OverlapResult result = _classify(<List<double>>[...out, ...back.skip(1), ...again.skip(1)]);

      final int start = out.length + back.length - 1;
      expect(_repeatCount(result.passCount, start), greaterThan((again.length - 1) * 0.8), reason: 'the street was driven before');
    });

    test('a divided carriageway 20 m away is the same road at 250 m spacing', () {
      final List<List<double>> out = _leg(2500, 0, step: 250);
      final List<List<double>> back = _leg(2500, 0, step: 250, drift: 20).reversed.toList();
      final OverlapResult result = _classify(<List<double>>[...out, ...back.skip(1)]);

      expect(_repeatCount(result.passCount, out.length), greaterThan((back.length - 1) * 0.5), reason: 'the other lane is the same road');
    });
  });

  group('a sloppy fix is still the same road', () {
    test('the return pass 30 m off the first is a repeat and is drawn on it', () {
      final List<List<double>> out = _leg(2000, 0, step: 25);
      final List<List<double>> back = _leg(2000, 0, step: 25, drift: 30).reversed.toList();
      final OverlapResult result = _classify(<List<double>>[...out, ...back.skip(1)]);

      expect(_repeatCount(result.passCount, out.length), greaterThan((back.length - 1) * 0.8), reason: '30 m of drift is a recording offset, not another street');

      // A repeat sample is moved onto the road it repeats, so the two colours
      // share one line instead of drawing a second road beside the first.
      var worst = 0.0;
      for (var i = out.length + 2; i < result.length - 2; i++) {
        if (result.passCount[i] < 2) continue;
        final double northOfFirstPass = (result.longitudeLatitude[i * 2 + 1] - _lat) * _metresPerDegreeLat;
        worst = math.max(worst, northOfFirstPass.abs());
      }
      expect(worst, lessThan(3.0), reason: 'a snapped repeat sits on the earlier line, not 30 m beside it');
    });

    test('a parallel street 45 m away stays a first pass', () {
      final List<List<double>> first = _leg(400, 0, step: 5);
      final List<List<double>> parallel = _leg(400, 0, step: 5, drift: 45);
      final OverlapResult result = _classify(<List<double>>[...first, ...parallel]);

      expect(_repeatCount(result.passCount, first.length), 0, reason: 'a street a block away is its own street');
    });

    test('the radius is the knob: 45 m of drift is a repeat when asked for', () {
      final List<List<double>> first = _leg(400, 0, step: 5);
      final List<List<double>> drifted = _leg(400, 0, step: 5, drift: 45);
      final OverlapResult result = _classify(<List<double>>[...first, ...drifted], config: const OverlapConfig(matchRadiusMeters: 50));

      expect(_repeatCount(result.passCount, first.length), greaterThan(drifted.length * 0.5));
    });
  });

  group('a crossing is not an overlap', () {
    test('driving across an earlier road at a right angle is not a repeat', () {
      final List<List<double>> northSouth = _leg(0, 3000, step: 10);
      final List<double> middle = northSouth[northSouth.length ~/ 2];
      final List<List<double>> crossing = <List<double>>[
        for (var i = 0; i <= 300; i++) <double>[middle[0] + (1500 * (i - 150) / 150) / _metresPerDegreeLng, middle[1]],
      ];
      final OverlapResult result = _classify(<List<double>>[...northSouth, ...crossing]);

      expect(_repeatCount(result.passCount, northSouth.length), 0, reason: 'the junction is not a shared road');
    });

    test('the direction rule can keep a one-way road one-way', () {
      final List<List<double>> out = _leg(2000, 0, step: 100);
      final List<List<double>> back = out.reversed.toList();
      final OverlapResult any = _classify(<List<double>>[...out, ...back.skip(1)]);
      final OverlapResult sameWay = _classify(<List<double>>[...out, ...back.skip(1)], config: const OverlapConfig(direction: OverlapDirection.same));
      final OverlapResult oppositeWay = _classify(<List<double>>[...out, ...back.skip(1)], config: const OverlapConfig(direction: OverlapDirection.opposite));

      expect(_repeatCount(any.passCount, out.length), greaterThan(5), reason: 'either direction counts by default');
      expect(sameWay.highestPass, 1, reason: 'driving back the other way is not the same direction of travel');
      expect(_repeatCount(oppositeWay.passCount, out.length), greaterThan(5), reason: 'the return leg is the opposite direction');
    });
  });

  group('a jump in the recording is not a road', () {
    test('the straight line of a jump out and back is not indexed', () {
      final List<List<double>> road = _leg(0, 2000, step: 5);
      final List<double> far = road.last;
      final List<List<double>> spiked = <List<double>>[...road, <double>[far[0] + 3000 / _metresPerDegreeLng, far[1]], far];
      // Later the vehicle drives the line the jump's chord crossed.
      final List<List<double>> crossed = <List<double>>[
        for (var i = 0; i <= 600; i++) <double>[far[0] + (3000 * i / 600) / _metresPerDegreeLng, far[1]],
      ];
      final OverlapResult result = _classify(<List<double>>[...spiked, ...crossed.skip(1)]);

      expect(_repeatCount(result.passCount, spiked.length + 20), 0, reason: 'a jump chord is not road geometry');
    });

    test('a timestamped jump is judged on its speed', () {
      final List<List<double>> road = _leg(0, 600, step: 50);
      final List<double> far = road.last;
      final List<List<double>> spiked = <List<double>>[...road, <double>[far[0] + 3000 / _metresPerDegreeLng, far[1]], far];
      final Float64List times = Float64List(spiked.length);
      for (var i = 0; i < spiked.length; i++) {
        // One report a minute, so the 3 km jump implies 180 000 km/h.
        times[i] = 60000.0 * i;
      }
      final OverlapResult result = RouteOverlap.classify(_pack(spiked), timeMs: times);

      expect(_repeatCount(result.passCount), lessThanOrEqualTo(2), reason: 'the jump is not road, so nothing here repeats');
    });
  });

  group('runs, not samples', () {
    test('a lone sample that lands on an old street is not a repeat', () {
      final List<List<double>> street = _leg(0, 2000, step: 10);
      // One sample 10 m from the street, far from it in time and travel.
      final List<List<double>> elsewhere = <List<double>>[..._leg(4000, 0, step: 100), <double>[street.first[0] + 10 / _metresPerDegreeLng, street.last[1]]];
      final OverlapResult result = _classify(<List<double>>[...street, ...elsewhere]);

      expect(_repeatCount(result.passCount, street.length, street.length + 1), 0, reason: 'one sample is a wobble, not a road');
    });

    test('a dead end driven out and back marks the way back', () {
      final List<List<double>> out = _leg(120, 0, step: 15);
      final List<List<double>> back = _leg(120, 0, step: 15, drift: 12).reversed.toList();
      final OverlapResult result = _classify(<List<double>>[...out, ...back.skip(1)]);

      expect(_repeatCount(result.passCount, out.length), greaterThan((back.length - 1) * 0.5));
    });
  });

  group('positions the recorder could not place', () {
    test('a sample without a fix is never a repeat and does not break the pass', () {
      final List<List<double>> out = _leg(1200, 0, step: 12);
      final List<List<double>> back = out.reversed.toList();
      final List<List<double>> track = <List<double>>[...out, ...back.skip(1)];
      final int missing = track.length ~/ 2;
      track[missing] = <double>[double.nan, double.nan];
      final OverlapResult result = _classify(track);

      expect(result.passCount[missing], 0, reason: 'no fix, no verdict');
      expect(_repeatCount(result.passCount), greaterThan(0), reason: 'the rest of the return is still marked');
      expect(result.longitudeLatitude[missing * 2].isNaN, isTrue, reason: 'a sample without a fix stays where it was');
    });
  });

  group('cost', () {
    test('10k points classify in the time a screen load has', () {
      final List<List<double>> forward = _leg(125000, 0, step: 25, latitude: _lat);
      final List<List<double>> backward = forward.reversed.toList();
      final Float64List track = _pack(<List<double>>[...forward, ...backward.skip(1)]);

      final Stopwatch watch = Stopwatch()..start();
      final OverlapResult result = RouteOverlap.classify(track);
      watch.stop();

      expect(result.length, track.length ~/ 2);
      expect(watch.elapsedMilliseconds, lessThan(600), reason: '20k points, once per track load');
    });

    test('80k dense points stay inside the isolate budget', () {
      final List<List<double>> forward = _leg(20000, 0, step: 0.5);
      final List<List<double>> backward = forward.reversed.toList();
      final Float64List track = _pack(<List<double>>[...forward, ...backward.skip(1)]);

      final Stopwatch watch = Stopwatch()..start();
      final OverlapResult result = RouteOverlap.classify(track);
      watch.stop();

      expect(result.highestPass, greaterThanOrEqualTo(2), reason: 'the dense return is still a repeat');
      expect(watch.elapsedMilliseconds, lessThan(2000), reason: '80k points, once per track load');
    });
  });
}
