// A one-off check of KartaView's public photo API from this machine:
//   dart run scripts/check_kartaview.dart [latitude longitude]
// It prints the nearest photos, walks a few frames the way the street view
// arrows would, and downloads the first image, so a broken endpoint, parser
// or walk shows up without opening the app.
import 'dart:io';

import 'package:trabcdefg/models/kartaview_photo.dart';
import 'package:trabcdefg/services/kartaview_service.dart';
import 'package:trabcdefg/src/utils/street_walk.dart';

Future<void> main(List<String> arguments) async {
  final double latitude = arguments.isNotEmpty ? double.parse(arguments[0]) : 37.7749;
  final double longitude = arguments.length > 1 ? double.parse(arguments[1]) : -122.4194;

  final KartaViewService service = KartaViewService();
  try {
    // The viewer asks for 360° photos as well: the unfiltered search leaves
    // them out.
    final List<KartaViewPhoto> photos = [...await service.nearbyPhotos(latitude, longitude, projection: 'SPHERE'), ...await service.nearbyPhotos(latitude, longitude)];
    stdout.writeln('nearest photos: ${photos.length}');
    if (photos.isEmpty) {
      stdout.writeln('no KartaView coverage at $latitude,$longitude');
      return;
    }

    for (final KartaViewPhoto photo in photos.take(3)) {
      stdout.writeln('  ${photo.id} seq=${photo.sequenceId} pano=${photo.isPanorama} heading=${photo.heading?.toStringAsFixed(1)}');
    }

    // The viewer takes the first frame that loads; dead files are skipped.
    KartaViewPhoto? shown;
    final Set<String> dead = {};
    for (final KartaViewPhoto photo in photos) {
      final String? url = photo.imageUrl;
      if (url == null) {
        dead.add(photo.id);
        continue;
      }
      try {
        final bytes = await service.imageBytes(url);
        final bool jpeg = bytes.length > 2 && bytes[0] == 0xff && bytes[1] == 0xd8;
        stdout.writeln('image: ${bytes.length} bytes, jpeg=$jpeg, pano=${photo.isPanorama}');
        stdout.writeln('url: $url');
        shown = photo;
        break;
      } catch (error) {
        stdout.writeln('dead frame ${photo.id}: $error');
        dead.add(photo.id);
      }
    }
    if (shown == null) {
      stderr.writeln('none of the ${photos.length} nearest photos could be fetched');
      exitCode = 1;
      return;
    }
    final KartaViewPhoto first = shown;

    // Walk forwards the way the › arrow does, refetching around each frame.
    KartaViewPhoto current = first;
    final Set<String> visited = {current.id};
    for (int step = 1; step <= 3; step++) {
      List<KartaViewPhoto> around = await service.nearbyPhotos(current.latitude, current.longitude);
      if (around.isEmpty) around = await service.nearbyPhotos(current.latitude, current.longitude, projection: 'SPHERE');
      final KartaViewPhoto? next = nextPhotoOnFoot(from: current, direction: current.heading ?? 0, candidates: around, visited: {...visited, ...dead});
      if (next == null) {
        stdout.writeln('walk: no photo ahead after $step step(s)');
        break;
      }
      stdout.writeln(
        'walk $step: ${current.id} -> ${next.id} '
        '(seq ${current.sequenceId} -> ${next.sequenceId}, '
        '${distanceMeters(current.latitude, current.longitude, next.latitude, next.longitude).round()} m)',
      );
      visited.add(next.id);
      current = next;
    }
  } finally {
    service.dispose();
  }
}
