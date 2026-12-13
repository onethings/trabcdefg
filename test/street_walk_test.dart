import 'package:flutter_test/flutter_test.dart';
import 'package:trabcdefg/models/kartaview_photo.dart';
import 'package:trabcdefg/src/utils/street_walk.dart';

KartaViewPhoto _photo(String id, double lat, double lng, {String? sequenceId, double? heading}) {
  return KartaViewPhoto(id: id, latitude: lat, longitude: lng, sequenceId: sequenceId, heading: heading);
}

void main() {
  test('a bearing points clockwise from north', () {
    expect(bearingDegrees(0, 0, 1, 0), closeTo(0, 1e-9));
    expect(bearingDegrees(0, 0, 0, 1), closeTo(90, 1e-9));
    expect(bearingDegrees(0, 0, -1, 0), closeTo(180, 1e-9));
    expect(bearingDegrees(0, 0, 0, -1), closeTo(270, 1e-9));
  });

  test('the gap between bearings takes the short way round', () {
    expect(bearingGap(350, 10), closeTo(20, 1e-9));
    expect(bearingGap(10, 350), closeTo(20, 1e-9));
    expect(bearingGap(0, 180), closeTo(180, 1e-9));
    expect(bearingGap(45, 45), closeTo(0, 1e-9));
  });

  test('distance is metric at street scale', () {
    // One thousandth of a degree of latitude is about 111 m.
    expect(distanceMeters(0, 0, 0.001, 0), closeTo(111.2, 0.5));
  });

  test('the step follows the heading and leaves photos behind it alone', () {
    final from = _photo('a', 0, 0, sequenceId: '1', heading: 0);
    final ahead = _photo('b', 0.0002, 0.00002, sequenceId: '1'); // ~22 m north-east
    final behind = _photo('c', -0.0002, 0, sequenceId: '1'); // ~22 m south

    final step = nextPhotoOnFoot(from: from, direction: 0, candidates: [ahead, behind]);

    expect(step?.id, 'b');
  });

  test('a street is walked through its own sequence first', () {
    final from = _photo('a', 0, 0, sequenceId: '1', heading: 0);
    final sameSequence = _photo('b', 0.0002, 0.00005, sequenceId: '1');
    final otherPass = _photo('c', 0.0002, 0, sequenceId: '2');

    final step = nextPhotoOnFoot(from: from, direction: 0, candidates: [otherPass, sameSequence]);

    expect(step?.id, 'b');
  });

  test('photos already walked through are never picked again', () {
    final from = _photo('a', 0, 0, sequenceId: '1', heading: 0);
    final ahead = _photo('b', 0.0002, 0, sequenceId: '1');

    expect(nextPhotoOnFoot(from: from, direction: 0, candidates: [ahead], visited: {'b'}), isNull);
  });

  test('nothing is returned when the only photos lie outside the walking window', () {
    final from = _photo('a', 0, 0, heading: 0);
    // Behind the walker, beyond the angle window.
    final behind = _photo('b', -0.0002, 0);
    expect(nextPhotoOnFoot(from: from, direction: 0, candidates: [behind]), isNull);

    // Ahead but past the distance limit.
    final farAhead = _photo('c', 0.01, 0); // ~1.1 km
    expect(nextPhotoOnFoot(from: from, direction: 0, candidates: [farAhead]), isNull);
  });

  test('the nearest photo ahead wins', () {
    final from = _photo('a', 0, 0, sequenceId: '1', heading: 0);
    final near = _photo('b', 0.0001, 0, sequenceId: '1'); // ~11 m north
    final far = _photo('c', 0.0004, 0.0003, sequenceId: '1'); // ~50 m north-east

    expect(nextPhotoOnFoot(from: from, direction: 0, candidates: [far, near])?.id, 'b');
  });

  test('an odd geometry still picks the frame closest to the walk direction', () {
    final from = _photo('a', 51.5, -0.12, heading: 90);
    final east = _photo('b', 51.5, -0.1197, heading: 90);
    final diagonally = _photo('c', 51.5002, -0.1199, heading: 90);

    final step = nextPhotoOnFoot(from: from, direction: 90, candidates: [east, diagonally]);
    expect(step, isNotNull);

    final bearing = bearingDegrees(from.latitude, from.longitude, step!.latitude, step.longitude);
    expect(bearingGap(bearing, 90), lessThan(70));
  });
}
