import 'dart:convert';

/// One KartaView (formerly OpenStreetCam) street-level photo, trimmed to what
/// the street view screen needs to draw and to walk with.
class KartaViewPhoto {
  final String id;
  final String? sequenceId;
  final int? sequenceIndex;
  final double latitude;
  final double longitude;

  /// Camera direction in degrees clockwise from north; null when the device
  /// had no compass (KartaView stores a plain 0 for those drives).
  final double? heading;

  /// True for an equirectangular 360° image, the only one that wraps around.
  final bool isPanorama;

  final DateTime? takenAt;

  /// Image address through KartaView's CDN proxy, already sized for this
  /// screen; null when the record names no processed file.
  final String? imageUrl;

  const KartaViewPhoto({required this.id, required this.latitude, required this.longitude, this.sequenceId, this.sequenceIndex, this.heading, this.isPanorama = false, this.takenAt, this.imageUrl});

  /// A photo record from the KartaView photo API, or null when the record
  /// cannot be placed (no id, no valid coordinates).
  static KartaViewPhoto? fromJson(Map<String, dynamic> record) {
    final id = record['id'];
    if (id == null) return null;

    // The road-matched position is the one to draw from; the raw fix is only
    // a fallback. 0,0 is a missing fix, not a photo in the Gulf of Guinea.
    final lat = _firstNonZero(_number(record['matchLat']), _number(record['lat']));
    final lng = _firstNonZero(_number(record['matchLng']), _number(record['lng']));
    if (lat == null || lng == null) return null;
    // 0,0 is a missing fix, not a photo in the Gulf of Guinea.
    if ((lat == 0 && lng == 0) || lat.abs() > 90 || lng.abs() > 180) return null;

    final isPano = record['projection'] == 'SPHERE' || (_number(record['fieldOfView']) ?? 0) >= 360;

    // The processed file of a 360° photo is the wrapped (equirectangular)
    // image; without that path the photo only has its flat front view.
    final processed = _fileUrl(record, 'filepathProc', 'fileurlProc');
    final panoSource = isPano && processed != null && processed.contains('wrapped') ? processed : null;

    return KartaViewPhoto(
      id: id.toString(),
      sequenceId: record['sequenceId']?.toString(),
      sequenceIndex: _integer(record['sequenceIndex']),
      latitude: lat,
      longitude: lng,
      heading: _heading(record['heading']),
      isPanorama: panoSource != null,
      takenAt: _time(record['shotDate']) ?? _time(record['dateAdded']),
      imageUrl: panoSource == null ? _cdnUrl(processed, const [1600, 1200]) : _cdnUrl(panoSource, const [2048, 1024]),
    );
  }

  /// A photo-storage address, or null. The API's `fileurl*` fields always
  /// name storage1, so a photo kept on storage2… is only at its `storage`
  /// host; a `fileurl*` fallback has to point at KartaView's storage itself.
  static String? _fileUrl(Map<String, dynamic> record, String pathKey, String urlKey) {
    final storage = record['storage']?.toString() ?? '';
    final path = record[pathKey];
    if (RegExp(r'^storage\d+$').hasMatch(storage) && path is String && path.isNotEmpty) {
      return 'https://$storage.openstreetcam.org/files/photo/$path';
    }
    final url = record[urlKey];
    if (url is String && RegExp(r'^https://storage\d+\.openstreetcam\.org/').hasMatch(url)) return url;
    return null;
  }

  /// KartaView's image proxy: a `pr:sharp` prefix resizes a photo given its
  /// base64url storage address, which also serves hosts that answer 502.
  static String? _cdnUrl(String? source, List<int> size) {
    if (source == null) return null;
    final encoded = base64Url.encode(utf8.encode(source)).replaceAll('=', '');
    return 'https://cdn.kartaview.org/pr:sharp/rs:fit:${size[0]}:${size[1]}/$encoded';
  }

  static double? _number(Object? value) {
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value);
    return null;
  }

  static int? _integer(Object? value) {
    final number = _number(value);
    if (number == null) return null;
    return number.round();
  }

  /// A 0 heading is a device without a compass, not north.
  static double? _heading(Object? value) {
    final number = _number(value);
    if (number == null || number == 0) return null;
    return number;
  }

  static DateTime? _time(Object? value) {
    if (value is! String || value.length < 10) return null;
    final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})(?:[ T](\d{2}):(\d{2})(?::(\d{2}))?)?').firstMatch(value);
    if (match == null) return null;
    final year = int.parse(match.group(1)!);
    if (year < 1990) return null;
    return DateTime.utc(year, int.parse(match.group(2)!), int.parse(match.group(3)!), int.parse(match.group(4) ?? '0'), int.parse(match.group(5) ?? '0'), int.parse(match.group(6) ?? '0'));
  }

  static double? _firstNonZero(double? first, double? second) {
    if (first != null && (first != 0 || second == null)) return first;
    return second;
  }
}
