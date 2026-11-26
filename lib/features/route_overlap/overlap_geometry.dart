// Metre plane and trigonometry shared by the overlap classifier.
//
// Every threshold in this feature is a distance in metres and every heading is
// a compass bearing, so the same configuration reads the same wherever the
// vehicle recorded it. The track is projected once with an equirectangular
// approximation around the track's own mean latitude: over the tens of
// kilometres a day's recording covers the error is far below the 30 m match
// radius, and the projection keeps the hot loop free of trigonometry.
import 'dart:math' as math;
import 'dart:typed_data';

const double _metresPerDegreeLatitude = 110574.0;

/// The track's coordinates as east/north metres. Longitude is scaled at the
/// track's mean latitude and latitude at a fixed metres-per-degree.
class OverlapPlane {
  OverlapPlane._(this.metresPerDegreeLongitude);

  /// Builds the plane for [lngLatPairs]. A track without a single finite
  /// latitude falls back to the equator, where the scale is the widest.
  factory OverlapPlane.of(Float64List lngLatPairs) {
    var sum = 0.0;
    var count = 0;
    final int points = lngLatPairs.length ~/ 2;
    for (var i = 0; i < points; i++) {
      final double latitude = lngLatPairs[i * 2 + 1];
      if (!latitude.isFinite) continue;
      sum += latitude;
      count++;
    }
    final double centre = count == 0 ? 0 : sum / count;
    return OverlapPlane._(111320.0 * math.cos(centre * math.pi / 180));
  }

  final double metresPerDegreeLongitude;

  double east(double longitude) => longitude * metresPerDegreeLongitude;

  double north(double latitude) => latitude * _metresPerDegreeLatitude;

  double longitude(double east) => east / metresPerDegreeLongitude;

  double latitude(double north) => north / _metresPerDegreeLatitude;

  /// Straight-line distance in metres between two metre-plane points.
  static double between(double ax, double ay, double bx, double by) {
    final double dx = bx - ax;
    final double dy = by - ay;
    return math.sqrt(dx * dx + dy * dy);
  }

  /// Compass bearing of [ax],[ay] -> [bx],[by] in degrees, north being zero.
  static double bearing(double ax, double ay, double bx, double by) {
    final double dx = bx - ax;
    final double dy = by - ay;
    if (dx == 0 && dy == 0) return 0;
    final double degrees = math.atan2(dx, dy) * 180 / math.pi;
    return degrees < 0 ? degrees + 360 : degrees;
  }

  /// Smallest angle in degrees between two compass bearings.
  static double separation(double a, double b) {
    final double raw = (a - b).abs() % 360;
    return raw > 180 ? 360 - raw : raw;
  }

  /// Where [px],[py] falls along a..b, as the fraction of the segment. The
  /// fraction is clamped, so a point beyond either end measures to the end.
  static double fractionOnSegment(double px, double py, double ax, double ay, double bx, double by) {
    final double ex = bx - ax;
    final double ey = by - ay;
    final double lengthSquared = ex * ex + ey * ey;
    if (lengthSquared == 0) return 0;
    return (((px - ax) * ex + (py - ay) * ey) / lengthSquared).clamp(0.0, 1.0).toDouble();
  }
}
