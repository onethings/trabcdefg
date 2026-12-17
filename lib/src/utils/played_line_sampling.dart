// Which points of a track the played line is drawn through.
//
// A push replaces the whole GeoJSON source, so its cost is the vertex count the
// line carries, and that count grows with how much of the track has been
// walked. A uniform stride holds the count flat for a whole play-through.
//
// The colour-switch boundaries keep both of their neighbours. Sampling skips
// them otherwise, and a run of the other colour would start a stride away from
// where it really starts, which reads as a dashed line.

/// Vertex cap for one played-line push. A phone screen shows far fewer than
/// this many distinct points at any zoom, and the whole collection is
/// re-encoded and re-parsed on every push.
const int playedLineMaxVertices = 300;

/// Ascending, unique indices of the track points to draw, ending at
/// [lastIndex]. A uniform stride of [lastIndex] ~/ [maxVertices] when that is
/// more than one, plus both sides of every boundary up to [lastIndex].
List<int> playedLineIndices({
  required int lastIndex,
  int maxVertices = playedLineMaxVertices,
  List<int> colourBoundaries = const <int>[],
}) {
  if (lastIndex < 0) return const <int>[];
  final int step = lastIndex + 1 > maxVertices ? (lastIndex + 1) ~/ maxVertices : 1;
  final Set<int> indices = <int>{};
  for (var i = 0; i <= lastIndex; i += step) {
    indices.add(i);
  }
  indices.add(lastIndex);
  for (final int boundary in colourBoundaries) {
    if (boundary > lastIndex) break;
    if (boundary > 0) indices.add(boundary - 1);
    indices.add(boundary);
  }
  return indices.toList()..sort();
}
