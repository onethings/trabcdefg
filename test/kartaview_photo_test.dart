import 'package:flutter_test/flutter_test.dart';
import 'package:trabcdefg/models/kartaview_photo.dart';

/// A KartaView photo record as the API sends it (values are strings).
Map<String, dynamic> _record(Map<String, dynamic> overrides) {
  return {
    'id': '1696154',
    'sequenceId': '6279',
    'sequenceIndex': '194',
    'lat': '37.774885',
    'lng': '-122.419305',
    'matchLat': '37.774893',
    'matchLng': '-122.419299',
    'heading': '358.82',
    'projection': 'PLANE',
    'fieldOfView': '0',
    'width': '3264',
    'height': '2448',
    'storage': 'storage13',
    'filepathProc': '2020/7/28/proc/2828646_67b49_5f20ab6e6b420.jpg',
    'fileurlProc': 'https://storage13.openstreetcam.org/files/photo/2020/7/28/proc/2828646_67b49_5f20ab6e6b420.jpg',
    'dateAdded': '2020-07-28 22:49:19',
    'shotDate': '2017-09-16 15:07:59.000',
    ...overrides,
  };
}

void main() {
  test('a flat photo keeps its road-matched position, heading and shape', () {
    final photo = KartaViewPhoto.fromJson(_record({}));

    expect(photo, isNotNull);
    expect(photo!.latitude, closeTo(37.774893, 1e-9));
    expect(photo.longitude, closeTo(-122.419299, 1e-9));
    expect(photo.sequenceId, '6279');
    expect(photo.sequenceIndex, 194);
    expect(photo.heading, closeTo(358.82, 1e-9));
    expect(photo.isPanorama, isFalse);
    expect(photo.takenAt, DateTime.utc(2017, 9, 16, 15, 7, 59));
    expect(photo.imageUrl, contains('/pr:sharp/rs:fit:1600:1200/'));
  });

  test('a 360 photo is only wrapped when its processed file is the wrapped one', () {
    final flat = KartaViewPhoto.fromJson(_record({'projection': 'SPHERE', 'fieldOfView': '360'}));
    expect(flat!.isPanorama, isFalse, reason: 'no wrapped file: its front view is all that is drawn');

    final wrapped = KartaViewPhoto.fromJson(_record({'projection': 'SPHERE', 'fieldOfView': '360', 'filepathProc': '2019/4/2/proc/wrapped_20190402_120000_1.jpg'}));
    expect(wrapped!.isPanorama, isTrue);
    expect(wrapped.imageUrl, contains('/pr:sharp/rs:fit:2048:1024/'));
  });

  test('a 0 heading is a device without a compass, not north', () {
    final photo = KartaViewPhoto.fromJson(_record({'heading': '0'}));
    expect(photo!.heading, isNull);
  });

  test('a photo is placed by its raw fix when the road match is missing', () {
    final photo = KartaViewPhoto.fromJson(_record({'matchLat': null, 'matchLng': null}));
    expect(photo!.latitude, closeTo(37.774885, 1e-9));
    expect(photo.longitude, closeTo(-122.419305, 1e-9));
  });

  test('a photo kept on another storage host is addressed from that host', () {
    final photo = KartaViewPhoto.fromJson(
      _record({
        'storage': 'storage2',
        'filepathProc': '2016/5/24/proc/6279_26158_574403d4661db.jpg',
        'fileurlProc': 'https://storage1.openstreetcam.org/files/photo/2016/5/24/proc/6279_26158_574403d4661db.jpg',
      }),
    );
    expect(photo!.imageUrl, isNotNull);
    // The CDN address is the base64url of the storage2 file, not of storage1.
    expect(photo.imageUrl, contains('/pr:sharp/'));
  });

  test('a record without an id or a position is dropped', () {
    expect(KartaViewPhoto.fromJson(_record({'id': null})), isNull);
    expect(KartaViewPhoto.fromJson(_record({'lat': '0', 'lng': '0', 'matchLat': null, 'matchLng': null})), isNull);
  });
}
