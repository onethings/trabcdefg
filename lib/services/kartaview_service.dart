import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:trabcdefg/models/kartaview_photo.dart';

/// KartaView (formerly OpenStreetCam) street-level photos.
///
/// The read endpoints at api.kartaview.org are public and keyless: nothing has
/// to be registered to browse photos. A token is only forwarded when one is
/// handed to the build (`--dart-define=KARTAVIEW_API_KEY=...`), and even then
/// it stays out of the repository because it is a build flag, never a file.
class KartaViewService {
  KartaViewService({http.Client? client}) : _client = client ?? http.Client();

  static const String _apiHost = 'api.kartaview.org';

  /// Optional registered token; empty means the keyless public API.
  static const String _apiKey = String.fromEnvironment('KARTAVIEW_API_KEY');

  static const Duration _timeout = Duration(seconds: 15);

  final http.Client _client;

  /// Photos nearest to a point, nearest first. Empty when KartaView has no
  /// coverage around it (coverage is crowdsourced street by street).
  ///
  /// KartaView's unfiltered search leaves 360° photos out, so a street that
  /// only has panoramas reads as empty without [projection]; pass 'SPHERE' to
  /// ask for them.
  Future<List<KartaViewPhoto>> nearbyPhotos(double latitude, double longitude, {int limit = 12, String? projection}) async {
    final uri = Uri.https(_apiHost, '/2.0/photo/', {
      'lat': latitude.toStringAsFixed(7),
      'lng': longitude.toStringAsFixed(7),
      // The zoom the API reads as "the tens of metres around this point".
      'zoomLevel': '18',
      'itemsPerPage': '$limit',
      'projection': ?projection,
      if (_apiKey.isNotEmpty) 'accessToken': _apiKey,
    });

    final result = await _getResult(uri);
    final data = result['data'];
    if (data is! List) return const [];

    return data.whereType<Map<String, dynamic>>().map(KartaViewPhoto.fromJson).whereType<KartaViewPhoto>().toList();
  }

  /// The bytes of a photo from KartaView's image proxy.
  Future<Uint8List> imageBytes(String url) async {
    final http.Response response;
    try {
      response = await _client.get(Uri.parse(url)).timeout(_timeout);
    } on TimeoutException {
      throw const KartaViewException('KartaView did not answer in time');
    }
    if (response.statusCode != 200 || response.bodyBytes.isEmpty) {
      throw KartaViewException('KartaView answered HTTP ${response.statusCode} for a photo');
    }
    return response.bodyBytes;
  }

  void dispose() => _client.close();

  Future<Map<String, dynamic>> _getResult(Uri uri) async {
    http.Response response;
    try {
      response = await _client.get(uri, headers: const {'Accept': 'application/json'}).timeout(_timeout);
    } on TimeoutException {
      throw const KartaViewException('KartaView did not answer in time');
    }

    final Object? body;
    try {
      body = jsonDecode(utf8.decode(response.bodyBytes));
    } catch (_) {
      throw KartaViewException('KartaView answered HTTP ${response.statusCode}');
    }
    if (body is! Map<String, dynamic>) {
      throw KartaViewException('KartaView answered HTTP ${response.statusCode}');
    }

    // 600 ok, 601 empty, 602 partial; anything else is a refusal.
    final code = (body['status'] as Map<String, dynamic>?)?['apiCode'];
    if (code is num && (code < 600 || code > 603)) {
      throw KartaViewException('KartaView refused the request (code $code)');
    }
    final result = body['result'];
    return result is Map<String, dynamic> ? result : const <String, dynamic>{};
  }
}

class KartaViewException implements Exception {
  final String message;

  const KartaViewException(this.message);

  @override
  String toString() => message;
}
