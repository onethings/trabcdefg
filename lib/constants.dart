// lib/constants.dart
// Application-wide constants for the TracDefg app.
class AppConstants {
  static const String appName = 'Trabcdefg';
  /// The server the app starts on. Overridable at build time so a measurement
  /// build can point at `scripts/mock_traccar_server.py` without editing this
  /// file: `flutter build apk --dart-define=TRACCAR_SERVER_URL=http://host:8082`.
  static const String traccarServerUrl = String.fromEnvironment('TRACCAR_SERVER_URL', defaultValue: 'https://demo3.traccar.org');
  static const String traccarApiUrl = '$traccarServerUrl/api';

  static const List<String> officialServers = [
    'https://demo.traccar.org',
    'https://demo2.traccar.org',
    'https://demo3.traccar.org',
    'https://demo4.traccar.org',
    'https://server.traccar.org',
    'http://localhost:8082',
    'http://localhost:3000',
  ];
}