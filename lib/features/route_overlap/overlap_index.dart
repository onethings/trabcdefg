// Spatial index of the track's earlier geometry as directed pieces.
//
// The first pass over a road is cut into pieces about [cellMeters] long and
// stored in a grid whose cell is exactly the match radius, so a later sample
// only has to look at nine cells to find every piece it could possibly be
// within the radius of. Pieces are stored instead of whole segments: a long
// chord between two sparse samples then touches only the cells it really
// crosses, and a sample offset sideways from the old recording still finds it.
import 'dart:math' as math;

/// One directed piece of the recorded track. [travelAtStart] and [travelAtEnd]
/// are the track's cumulative travel distance at the piece's ends, which is how
/// the classifier tells a later pass from the metres it just drove itself.
class OverlapEdge {
  OverlapEdge({
    required this.startX,
    required this.startY,
    required this.endX,
    required this.endY,
    required this.heading,
    required this.travelAtStart,
    required this.travelAtEnd,
  }) : lastVisitTravel = travelAtEnd;

  final double startX;
  final double startY;
  final double endX;
  final double endY;

  /// Compass bearing of the piece, in degrees.
  final double heading;

  final double travelAtStart;
  final double travelAtEnd;

  /// How many passes have used this piece. The pass that laid it down counts as
  /// the first, so a piece's value is also the pass number of its latest visit.
  int visits = 1;

  /// Travel distance of the last sample matched here, so the next pass has to
  /// be a full gap behind it before it counts again.
  double lastVisitTravel;
}

/// Whether a piece is allowed to answer for the sample being classified.
typedef OverlapEdgeFilter = bool Function(OverlapEdge edge);

class OverlapEdgeGrid {
  OverlapEdgeGrid({required this.cellMeters}) : assert(cellMeters > 0);

  final double cellMeters;
  final List<OverlapEdge> edges = <OverlapEdge>[];
  final Map<int, List<int>> _cells = <int, List<int>>{};

  int get length => edges.length;

  void add(OverlapEdge edge) {
    final int index = edges.length;
    edges.add(edge);
    final int minX = _cellX(math.min(edge.startX, edge.endX));
    final int maxX = _cellX(math.max(edge.startX, edge.endX));
    final int minY = _cellY(math.min(edge.startY, edge.endY));
    final int maxY = _cellY(math.max(edge.startY, edge.endY));
    for (var x = minX; x <= maxX; x++) {
      for (var y = minY; y <= maxY; y++) {
        (_cells[_key(x, y)] ??= <int>[]).add(index);
      }
    }
  }

  /// Index of the closest piece within [radiusMeters] of [x],[y] that [accept]
  /// allows, or -1 when there is none.
  int nearest({required double x, required double y, required double radiusMeters, required OverlapEdgeFilter accept}) {
    final double radiusSquared = radiusMeters * radiusMeters;
    final int cx = _cellX(x);
    final int cy = _cellY(y);
    var best = -1;
    var bestSquared = radiusSquared;
    for (var dx = -1; dx <= 1; dx++) {
      for (var dy = -1; dy <= 1; dy++) {
        final List<int>? candidates = _cells[_key(cx + dx, cy + dy)];
        if (candidates == null) continue;
        for (final int index in candidates) {
          final OverlapEdge edge = edges[index];
          final double squared = _squaredDistanceToEdge(x, y, edge);
          if (squared > bestSquared) continue;
          if (!accept(edge)) continue;
          best = index;
          bestSquared = squared;
        }
      }
    }
    return best;
  }

  int _cellX(double x) => (x / cellMeters).floor();
  int _cellY(double y) => (y / cellMeters).floor();
  int _key(int x, int y) => x * 1000003 + y;
}

/// Squared distance from a sample to a piece, kept allocation-free because the
/// match loop calls it once per candidate piece per sample.
double _squaredDistanceToEdge(double x, double y, OverlapEdge edge) {
  final double ex = edge.endX - edge.startX;
  final double ey = edge.endY - edge.startY;
  final double lengthSquared = ex * ex + ey * ey;
  if (lengthSquared == 0) {
    final double dx = x - edge.startX;
    final double dy = y - edge.startY;
    return dx * dx + dy * dy;
  }
  final double t = (((x - edge.startX) * ex + (y - edge.startY) * ey) / lengthSquared).clamp(0.0, 1.0).toDouble();
  final double dx = x - (edge.startX + ex * t);
  final double dy = y - (edge.startY + ey * t);
  return dx * dx + dy * dy;
}
