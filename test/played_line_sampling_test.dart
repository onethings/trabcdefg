import 'package:flutter_test/flutter_test.dart';
import 'package:trabcdefg/src/utils/played_line_sampling.dart';

void main() {
  test('a long track stays inside the vertex cap', () {
    final List<int> indices = playedLineIndices(lastIndex: 9999);

    expect(indices.length, lessThanOrEqualTo(playedLineMaxVertices * 2));
    expect(indices.first, 0);
    expect(indices.last, 9999);
    expect(indices, orderedEquals(List<int>.of(indices)..sort()));
    expect(indices.toSet().length, indices.length);
  });

  test('the cap holds for every track length', () {
    for (final int length in <int>[2, 300, 599, 600, 601, 1500, 12345, 80000]) {
      final List<int> indices = playedLineIndices(lastIndex: length - 1);
      expect(indices.length, lessThanOrEqualTo(playedLineMaxVertices * 2), reason: 'track of $length points');
      expect(indices.last, length - 1, reason: 'track of $length points ends at the playhead');
    }
  });

  test('a short track is drawn point by point', () {
    expect(playedLineIndices(lastIndex: 3), <int>[0, 1, 2, 3]);
    expect(playedLineIndices(lastIndex: 0), <int>[0]);
    expect(playedLineIndices(lastIndex: -1), isEmpty);
  });

  test('both sides of a colour switch survive the stride', () {
    final List<int> indices = playedLineIndices(lastIndex: 9999, colourBoundaries: <int>[1234, 5000]);

    expect(indices, contains(1233));
    expect(indices, contains(1234));
    expect(indices, contains(4999));
    expect(indices, contains(5000));
    expect(indices, orderedEquals(List<int>.of(indices)..sort()));
  });

  test('a colour switch past the playhead is not drawn yet', () {
    final List<int> indices = playedLineIndices(lastIndex: 500, colourBoundaries: <int>[1200]);

    expect(indices.last, 500);
    expect(indices, isNot(contains(1200)));
  });

  test('a switch at the very first point does not ask for index -1', () {
    expect(playedLineIndices(lastIndex: 10, colourBoundaries: <int>[0]), contains(0));
    expect(playedLineIndices(lastIndex: 10, colourBoundaries: <int>[0]).first, 0);
  });
}
