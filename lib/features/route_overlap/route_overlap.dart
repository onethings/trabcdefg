// Classifies which parts of a recorded track are road the vehicle has already
// driven, so a player can draw the later passes in a different colour.
//
// The whole classifier is point-to-piece distance in metres on a spatial grid
// of the earlier track, refined by three rules that separate "the same road
// again" from "a road that happens to run near the old one":
//
//   * travel gap. A piece only answers for a sample that is a full gap of
//     travel behind it, so a vehicle never matches the metres it just drove.
//   * heading. A sample crossing an old road at a right angle is an
//     intersection, not an overlap; only travel along the old road counts.
//   * runs. A repeat is real when it spans a stretch of road, which is what
//     removes an isolated GPS sample that happened to land on an old street.
//
// A repeat sample is snapped onto the piece it matched, so the drawn line lies
// on the earlier geometry instead of beside it, and each piece counts its own
// visits, which is the `passCount` a coloured route reports.
//
// Pure Dart on typed arrays: no Flutter, no network, no map matching service.
// A day's recording of 80 000 samples classifies in well under a second, so the
// screen can hand it to an isolate behind `compute`.
import 'dart:math' as math;
import 'dart:typed_data';

import 'overlap_geometry.dart';
import 'overlap_index.dart';

/// Which travel directions count as driving the same road again.
enum OverlapDirection {
  /// Either way round: a return trip along the same street is an overlap.
  any,

  /// Only when the later pass heads the same way as the earlier one.
  same,

  /// Only when the later pass heads the opposite way, i.e. the return leg.
  opposite,
}

/// Tuning for one classification run. The defaults are what the map draws with.
class OverlapConfig {
  const OverlapConfig({
    this.edgeStepMeters = 15,
    this.matchRadiusMeters = 35,
    this.minGapMeters = 100,
    this.minRunMeters = 25,
    this.bridgeMeters = 40,
    this.headingWindowMeters = 25,
    this.maxSpeedKmh = 200,
    this.direction = OverlapDirection.any,
  });

  /// Length of one stored piece of the earlier track. Shorter pieces follow a
  /// curve more closely and let a sample snap nearer to where it really is.
  final double edgeStepMeters;

  /// How far a sample may sit from the earlier track and still count as a
  /// repeat. This is the knob for GPS drift: raising it accepts more drift and
  /// starts merging genuinely separate parallel streets. 35 m takes a sloppy
  /// fix on a re-driven road and still leaves a street a normal block away
  /// (45 m and up) as a street of its own.
  final double matchRadiusMeters;

  /// Travel distance that has to separate two passes before the second counts,
  /// so the metres a vehicle drives on its way onto an old road are not a
  /// repeat of themselves.
  final double minGapMeters;

  /// Shortest run of road worth colouring. Drops isolated samples.
  final double minRunMeters;

  /// A gap this short between two repeat runs is a wobble in the earlier
  /// recording, not a gap in the road, so the two runs are joined.
  final double bridgeMeters;

  /// Travel distance either side of a sample used to measure its heading. Long
  /// enough to be steady at a 5 m sample spacing, short enough to follow a turn.
  final double headingWindowMeters;

  /// A chord that implies more than this is a bad fix or a lost recording, not
  /// a road, and is kept out of the index.
  final double maxSpeedKmh;

  final OverlapDirection direction;
}

/// The classifier's answer, in arrays index-aligned with the input track.
class OverlapResult {
  const OverlapResult(this.longitudeLatitude, this.passCount, this.repeatMeters, this.highestPass);

  /// Longitude/latitude interleaved, the same length as the input. A repeat
  /// sample sits on the earlier geometry it repeats; every other sample is
  /// where the recorder put it.
  final Float64List longitudeLatitude;

  /// 0 for a sample without a position, 1 for the first pass, and 2 or more for
  /// the number of the pass that produced it.
  final Uint8List passCount;

  /// Metres of track that is a later pass.
  final double repeatMeters;

  /// Highest pass number in the track; 1 when nothing repeats.
  final int highestPass;

  int get length => passCount.length;

  /// True when the sample at [index] is a later pass over earlier road.
  bool isRepeat(int index) => passCount[index] >= 2;
}

/// Above this, a chord is treated as a lost recording however long it took.
const double _maximumChordMeters = 10000;

/// Without timestamps a chord this many times longer than the ordinary step
/// beside it is the shape a bad fix leaves behind.
const double _gapRatio = 10;

/// A chord shorter than this is the same spot reported twice, not road. Kept at
/// a few centimetres rather than a metre so a device reporting every half metre
/// while it crawls is still recorded road.
const double _minimumChordMeters = 0.05;

/// A turn this sharp between two neighbouring samples ends the piece being
/// drawn, so a corner is where the road actually corners instead of where the
/// fixed step happens to land.
const double _cornerDegrees = 30;

/// Headings within this of each other are the same direction of travel.
const double _sameDirectionDegrees = 45;

/// Headings further apart than this are the opposite direction of travel.
const double _oppositeDirectionDegrees = 135;

class RouteOverlap {
  const RouteOverlap._();

  /// Returns the pass number of every sample of [lngLatPairs], plus the track
  /// with its repeat samples snapped onto the road they repeat.
  ///
  /// [timeMs] is the recording time of each sample in milliseconds. It is
  /// optional: with it, a chord is judged against real speed, so a slow crawl
  /// followed by a clear stretch stays recorded road instead of being dropped
  /// as a gap. Without it the classifier falls back to comparing a chord with
  /// the step beside it.
  static OverlapResult classify(Float64List lngLatPairs, {Float64List? timeMs, OverlapConfig config = const OverlapConfig()}) {
    final int count = lngLatPairs.length ~/ 2;
    final Uint8List passCount = Uint8List(count);
    final Float64List coordinates = Float64List.fromList(lngLatPairs);
    if (count < 2) return OverlapResult(coordinates, passCount, 0, 1);

    final OverlapPlane plane = OverlapPlane.of(lngLatPairs);
    final Float64List east = Float64List(count);
    final Float64List north = Float64List(count);
    final Uint8List located = Uint8List(count);
    for (var i = 0; i < count; i++) {
      final double longitude = lngLatPairs[i * 2];
      final double latitude = lngLatPairs[i * 2 + 1];
      if (!longitude.isFinite || !latitude.isFinite) continue;
      east[i] = plane.east(longitude);
      north[i] = plane.north(latitude);
      located[i] = 1;
      passCount[i] = 1;
    }

    // Cumulative travel. A step to or from a sample without a position adds
    // nothing, which keeps the series monotonic and the gaps measurable.
    final Float64List travelled = Float64List(count);
    for (var i = 1; i < count; i++) {
      if (located[i - 1] == 0 || located[i] == 0) {
        travelled[i] = travelled[i - 1];
        continue;
      }
      travelled[i] = travelled[i - 1] + OverlapPlane.between(east[i - 1], north[i - 1], east[i], north[i]);
    }

    final Float64List chords = Float64List(count);
    for (var i = 0; i + 1 < count; i++) {
      chords[i] = located[i] == 0 || located[i + 1] == 0 ? double.infinity : OverlapPlane.between(east[i], north[i], east[i + 1], north[i + 1]);
    }
    final Uint8List recordingGap = _recordingGaps(chords, count, timeMs, config);

    final Float64List heading = _headings(east, north, travelled, located, count, config.headingWindowMeters);

    final OverlapEdgeGrid grid = OverlapEdgeGrid(cellMeters: config.matchRadiusMeters);
    final _RoadPen pen = _RoadPen();
    final double radius = config.matchRadiusMeters;
    final double minGap = config.minGapMeters;

    for (var i = 0; i < count; i++) {
      if (located[i] == 0) continue;
      final double sampleHeading = heading[i];
      final int piece = grid.nearest(
        x: east[i],
        y: north[i],
        radiusMeters: radius,
        accept: (OverlapEdge edge) {
          if (travelled[i] - edge.travelAtEnd < minGap) return false;
          if (sampleHeading < 0) return true;
          final double apart = OverlapPlane.separation(sampleHeading, edge.heading);
          return switch (config.direction) {
            OverlapDirection.any => apart <= _sameDirectionDegrees || apart >= _oppositeDirectionDegrees,
            OverlapDirection.same => apart <= _sameDirectionDegrees,
            OverlapDirection.opposite => apart >= _oppositeDirectionDegrees,
          };
        },
      );

      if (piece < 0) {
        // New road: lay it into the index so a later pass can find it. A sample
        // that matched already had its road indexed by an earlier pass.
        if (i > 0) _layRoad(grid, pen, east, north, travelled, chords, recordingGap, heading, i - 1, config);
        continue;
      }

      pen.active = false;
      final OverlapEdge edge = grid.edges[piece];
      if (travelled[i] - edge.lastVisitTravel >= minGap) edge.visits++;
      edge.lastVisitTravel = travelled[i];
      passCount[i] = edge.visits;

      final double along = OverlapPlane.fractionOnSegment(east[i], north[i], edge.startX, edge.startY, edge.endX, edge.endY);
      coordinates[i * 2] = plane.longitude(edge.startX + (edge.endX - edge.startX) * along);
      coordinates[i * 2 + 1] = plane.latitude(edge.startY + (edge.endY - edge.startY) * along);
    }

    pen.flush(grid, east, north, travelled, located, count, config);

    final double repeatMeters = _keepRepeatRuns(
      passCount: passCount,
      travelled: travelled,
      chords: chords,
      coordinates: coordinates,
      raw: lngLatPairs,
      east: east,
      north: north,
      plane: plane,
      grid: grid,
      config: config,
    );

    var highest = 1;
    for (var i = 0; i < count; i++) {
      if (passCount[i] > highest) highest = passCount[i];
    }
    return OverlapResult(coordinates, passCount, repeatMeters, highest);
  }

  /// Marks the chords that are a bad fix or a lost recording rather than road.
  static Uint8List _recordingGaps(Float64List chords, int count, Float64List? timeMs, OverlapConfig config) {
    final Uint8List gap = Uint8List(count);
    for (var i = 0; i + 1 < count; i++) {
      final double chord = chords[i];
      if (!chord.isFinite || chord > _maximumChordMeters) {
        gap[i] = 1;
        continue;
      }
      final double? seconds = _secondsBetween(timeMs, i);
      if (seconds != null) {
        if (chord / seconds * 3.6 > config.maxSpeedKmh) gap[i] = 1;
        continue;
      }
      // No clock to check the chord against, so compare it with the ordinary
      // step beside it: a jump is long next to the step before or after it,
      // while a genuinely sparse stretch is long on both sides.
      var shortest = double.infinity;
      for (final int other in <int>[i - 1, i + 1]) {
        if (other < 0 || other + 1 >= count) continue;
        final double beside = chords[other];
        if (!beside.isFinite || beside < _minimumChordMeters) continue;
        if (beside < shortest) shortest = beside;
      }
      if (shortest.isFinite && chord > _gapRatio * shortest) gap[i] = 1;
    }
    return gap;
  }

  static double? _secondsBetween(Float64List? timeMs, int index) {
    if (timeMs == null || index + 1 >= timeMs.length) return null;
    final double from = timeMs[index];
    final double to = timeMs[index + 1];
    if (!from.isFinite || !to.isFinite) return null;
    final double seconds = (to - from) / 1000;
    // Two reports inside the same second cannot be checked against a speed, and
    // treating them as instantaneous would call every step a bad fix.
    return seconds < 1 ? null : seconds;
  }

  /// The heading of the road at each sample, measured across a window of travel
  /// rather than between neighbouring samples, so a dense recording does not
  /// read the noise of one step as a turn. Negative means unknown.
  static Float64List _headings(Float64List east, Float64List north, Float64List travelled, Uint8List located, int count, double windowMeters) {
    final Float64List heading = Float64List(count)..fillRange(0, count, -1);
    if (windowMeters <= 0) return heading;
    var before = 0;
    var after = 0;
    for (var i = 0; i < count; i++) {
      if (located[i] == 0) continue;
      if (after < i) after = i;
      while (before + 1 < i && travelled[i] - travelled[before + 1] >= windowMeters) {
        before++;
      }
      while (after + 1 < count && travelled[after] - travelled[i] < windowMeters) {
        after++;
      }
      if (located[before] == 0 || located[after] == 0 || before == after) continue;
      heading[i] = OverlapPlane.bearing(east[before], north[before], east[after], north[after]);
    }
    return heading;
  }

  /// Adds the chord from [start] to [start] + 1 to the pieces of earlier road,
  /// drawing pieces about [OverlapConfig.edgeStepMeters] long.
  ///
  /// Pieces are measured from the end of the last piece rather than one per
  /// chord, because a device reporting every half metre would otherwise put
  /// sixty pieces in one cell and pay for all of them on every later sample.
  /// A corner ends the piece in progress, so the step never cuts across one.
  static void _layRoad(
    OverlapEdgeGrid grid,
    _RoadPen pen,
    Float64List east,
    Float64List north,
    Float64List travelled,
    Float64List chords,
    Uint8List recordingGap,
    Float64List heading,
    int start,
    OverlapConfig config,
  ) {
    if (recordingGap[start] == 1) {
      pen.active = false;
      return;
    }
    final double length = chords[start];
    if (!length.isFinite || length < _minimumChordMeters) return;

    if (!pen.active) {
      pen.start(east[start], north[start], travelled[start]);
    } else if (heading[start] >= 0 && heading[start + 1] >= 0 && OverlapPlane.separation(heading[start], heading[start + 1]) > _cornerDegrees) {
      pen.flushAt(grid, east[start], north[start], travelled[start], config);
    }

    final double span = OverlapPlane.between(pen.anchorX, pen.anchorY, east[start + 1], north[start + 1]);
    if (span < config.edgeStepMeters) return;
    pen.emit(grid, east[start + 1], north[start + 1], travelled[start + 1], config);
  }

  /// Joins repeat runs across short wobbles, drops the runs too short to be a
  /// road, and returns the metres of track left as a later pass.
  static double _keepRepeatRuns({
    required Uint8List passCount,
    required Float64List travelled,
    required Float64List chords,
    required Float64List coordinates,
    required Float64List raw,
    required Float64List east,
    required Float64List north,
    required OverlapPlane plane,
    required OverlapEdgeGrid grid,
    required OverlapConfig config,
  }) {
    final int count = passCount.length;
    final List<int> starts = <int>[];
    final List<int> ends = <int>[];
    var runStart = -1;
    for (var i = 0; i < count; i++) {
      if (passCount[i] < 2) {
        runStart = -1;
        continue;
      }
      if (runStart < 0) {
        runStart = i;
        starts.add(i);
        ends.add(i);
      } else {
        ends[ends.length - 1] = i;
      }
    }
    if (starts.isEmpty) return 0;

    // Bridge a run to the next when the gap between them is short: the earlier
    // recording wobbled off the road for a sample or two, the road did not end.
    final List<int> mergedStarts = <int>[starts.first];
    final List<int> mergedEnds = <int>[ends.first];
    for (var r = 1; r < starts.length; r++) {
      final int gapStart = mergedEnds.last + 1;
      final int gapEnd = starts[r] - 1;
      if (travelled[starts[r]] - travelled[mergedEnds.last] <= config.bridgeMeters) {
        for (var i = gapStart; i <= gapEnd; i++) {
          passCount[i] = math.max(passCount[mergedEnds.last], passCount[starts[r]]);
          _snapSample(coordinates, east, north, plane, grid, i, config.matchRadiusMeters);
        }
        mergedEnds[mergedEnds.length - 1] = ends[r];
      } else {
        mergedStarts.add(starts[r]);
        mergedEnds.add(ends[r]);
      }
    }

    var metres = 0.0;
    for (var r = 0; r < mergedStarts.length; r++) {
      final int start = mergedStarts[r];
      final int end = mergedEnds[r];
      final double length = travelled[end] - travelled[start];
      if (length < config.minRunMeters) {
        for (var i = start; i <= end; i++) {
          passCount[i] = 1;
          coordinates[i * 2] = raw[i * 2];
          coordinates[i * 2 + 1] = raw[i * 2 + 1];
        }
        continue;
      }
      for (var i = start; i < end; i++) {
        if (chords[i].isFinite) metres += chords[i];
      }
    }
    return metres;
  }

  /// Moves a sample onto the nearest earlier road within [radiusMeters], used
  /// for the samples inside a bridged gap that the direction rule skipped.
  static void _snapSample(Float64List coordinates, Float64List east, Float64List north, OverlapPlane plane, OverlapEdgeGrid grid, int index, double radiusMeters) {
    if (!east[index].isFinite || !north[index].isFinite) return;
    final int piece = grid.nearest(x: east[index], y: north[index], radiusMeters: radiusMeters, accept: (_) => true);
    if (piece < 0) return;
    final OverlapEdge edge = grid.edges[piece];
    final double along = OverlapPlane.fractionOnSegment(east[index], north[index], edge.startX, edge.startY, edge.endX, edge.endY);
    coordinates[index * 2] = plane.longitude(edge.startX + (edge.endX - edge.startX) * along);
    coordinates[index * 2 + 1] = plane.latitude(edge.startY + (edge.endY - edge.startY) * along);
  }
}

/// The stretch of road being written into pieces: the anchor where the last
/// piece ended, and where the pending piece has reached so far.
class _RoadPen {
  double anchorX = 0;
  double anchorY = 0;
  double anchorTravel = 0;
  bool active = false;

  void start(double x, double y, double travel) {
    anchorX = x;
    anchorY = y;
    anchorTravel = travel;
    active = true;
  }

  /// Ends the pending piece at a corner and anchors the next one there.
  void flushAt(OverlapEdgeGrid grid, double x, double y, double travel, OverlapConfig config) {
    if (active) _emit(grid, x, y, travel, config, split: false);
    start(x, y, travel);
  }

  /// Ends the pending piece at [x],[y], which is at least one step from the
  /// anchor, and anchors the next piece there.
  void emit(OverlapEdgeGrid grid, double x, double y, double travel, OverlapConfig config) {
    _emit(grid, x, y, travel, config, split: true);
    start(x, y, travel);
  }

  /// Closes the piece still pending when the track ends.
  void flush(OverlapEdgeGrid grid, Float64List east, Float64List north, Float64List travelled, Uint8List located, int count, OverlapConfig config) {
    if (!active) return;
    for (var i = count - 1; i >= 0; i--) {
      if (located[i] == 0) continue;
      _emit(grid, east[i], north[i], travelled[i], config, split: true);
      break;
    }
    active = false;
  }

  void _emit(OverlapEdgeGrid grid, double x, double y, double travel, OverlapConfig config, {required bool split}) {
    final double span = OverlapPlane.between(anchorX, anchorY, x, y);
    if (span < _minimumChordMeters) return;
    final int pieces = split ? math.max(1, (span / config.edgeStepMeters).ceil()) : 1;
    for (var k = 0; k < pieces; k++) {
      final double from = k / pieces;
      final double to = (k + 1) / pieces;
      final double startX = anchorX + (x - anchorX) * from;
      final double startY = anchorY + (y - anchorY) * from;
      final double endX = anchorX + (x - anchorX) * to;
      final double endY = anchorY + (y - anchorY) * to;
      grid.add(
        OverlapEdge(
          startX: startX,
          startY: startY,
          endX: endX,
          endY: endY,
          heading: OverlapPlane.bearing(startX, startY, endX, endY),
          travelAtStart: anchorTravel + (travel - anchorTravel) * from,
          travelAtEnd: anchorTravel + (travel - anchorTravel) * to,
        ),
      );
    }
  }
}
