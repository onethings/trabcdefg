import 'dart:math' as math;

import 'package:trabcdefg/models/kartaview_photo.dart';

/// Walking between KartaView photos the way Google's street view arrows do:
/// pick the nearest photo that lies in the direction you are heading.
///
/// All bearings are degrees clockwise from north, all distances metres.

/// Compass bearing from one point to another, in [0, 360).
double bearingDegrees(double fromLat, double fromLng, double toLat, double toLng) {
  final phi1 = fromLat * math.pi / 180;
  final phi2 = toLat * math.pi / 180;
  final dLng = (toLng - fromLng) * math.pi / 180;
  final y = math.sin(dLng) * math.cos(phi2);
  final x = math.cos(phi1) * math.sin(phi2) - math.sin(phi1) * math.cos(phi2) * math.cos(dLng);
  final degrees = math.atan2(y, x) * 180 / math.pi;
  return degrees < 0 ? degrees + 360 : degrees;
}

/// The smaller angle between two bearings, in [0, 180].
double bearingGap(double first, double second) {
  final difference = (first - second).abs() % 360;
  return difference > 180 ? 360 - difference : difference;
}

/// Distance between two coordinates, good to a few metres at street scale.
double distanceMeters(double fromLat, double fromLng, double toLat, double toLng) {
  const double earthRadius = 6371000;
  final dLat = (toLat - fromLat) * math.pi / 180;
  final dLng = (toLng - fromLng) * math.pi / 180;
  final a = math.sin(dLat / 2) * math.sin(dLat / 2) + math.cos(fromLat * math.pi / 180) * math.cos(toLat * math.pi / 180) * math.sin(dLng / 2) * math.sin(dLng / 2);
  return 2 * earthRadius * math.asin(math.min(1, math.sqrt(a)));
}

/// The photos that can be walked to from [from] towards [direction], best
/// first, or an empty list when nothing lies that way.
///
/// Candidates behind the walker are dropped, photos of the same sequence come
/// before a different pass over the street, and visited photos are left out so
/// walking forward then back cannot ping-pong between two frames. The caller
/// walks the list in order: a neighbour whose file is gone is skipped by
/// asking for the next one.
List<KartaViewPhoto> rankedStepsOnFoot({
  required KartaViewPhoto from,
  required double direction,
  required Iterable<KartaViewPhoto> candidates,
  Set<String> visited = const {},
  double windowDegrees = 70,
  double maxDistanceMeters = 250,
}) {
  final List<(KartaViewPhoto, double)> scored = [];

  for (final candidate in candidates) {
    if (candidate.id == from.id || visited.contains(candidate.id)) continue;

    final distance = distanceMeters(from.latitude, from.longitude, candidate.latitude, candidate.longitude);
    if (distance > maxDistanceMeters) continue;

    final bearing = bearingDegrees(from.latitude, from.longitude, candidate.latitude, candidate.longitude);
    final gap = bearingGap(bearing, direction);
    if (gap > windowDegrees) continue;

    // Nearest frame first; a different sequence pays a penalty so a street's
    // own frames are walked through before hopping to another pass of it.
    final sameSequence = candidate.sequenceId != null && candidate.sequenceId == from.sequenceId;
    scored.add((candidate, distance + gap * 0.5 + (sameSequence ? 0 : 25)));
  }

  scored.sort((a, b) => a.$2.compareTo(b.$2));
  return [for (final entry in scored) entry.$1];
}

/// The photo to step to from [from], or null when nothing lies that way.
KartaViewPhoto? nextPhotoOnFoot({
  required KartaViewPhoto from,
  required double direction,
  required Iterable<KartaViewPhoto> candidates,
  Set<String> visited = const {},
  double windowDegrees = 70,
  double maxDistanceMeters = 250,
}) {
  final steps = rankedStepsOnFoot(from: from, direction: direction, candidates: candidates, visited: visited, windowDegrees: windowDegrees, maxDistanceMeters: maxDistanceMeters);
  return steps.isEmpty ? null : steps.first;
}
