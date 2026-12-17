// Throwaway micro-benchmark for the WebSocket position packet path.
// Run: dart run bench/packet_bench.dart
import 'dart:convert';
import 'dart:math';

import 'package:trabcdefg/src/generated_api/api.dart' as api;

Map<String, dynamic> positionJson(int id, int deviceId, double lat, double lng) => {
      'id': id,
      'attributes': {'totalDistance': 123456.7, 'batteryLevel': 88, 'motion': true, 'ip': '10.0.0.5'},
      'deviceId': deviceId,
      'type': null,
      'protocol': 'osmand',
      'deviceTime': '2025-12-13T10:00:00.000+0000',
      'fixTime': '2025-12-13T10:00:00.000+0000',
      'serverTime': '2025-12-13T10:00:01.000+0000',
      'outdated': false,
      'valid': true,
      'latitude': lat,
      'longitude': lng,
      'altitude': 120.5,
      'speed': 12.3,
      'course': 45.6,
      'accuracy': 5.0,
      'network': null,
    };

void main(List<String> args) {
  final int devices = args.isEmpty ? 100 : int.parse(args[0]);
  final int rounds = 200;
  final rng = Random(7);

  final packetJson = {
    'positions': [
      for (int i = 0; i < devices; i++) positionJson(1000 + i, i + 1, 24.14 + rng.nextDouble() * 0.1, 120.67 + rng.nextDouble() * 0.1),
    ],
  };
  final String text = json.encode(packetJson);
  print('packet: $devices positions, ${text.length} chars');

  // Warmup.
  for (int i = 0; i < 20; i++) {
    _decodeAndParse(text);
  }

  final sw = Stopwatch();

  sw.start();
  for (int i = 0; i < rounds; i++) {
    json.decode(text);
  }
  sw.stop();
  final double decodeUs = sw.elapsedMicroseconds / rounds;
  print('json.decode                 ${decodeUs.toStringAsFixed(1)} us/packet');

  sw
    ..reset()
    ..start();
  for (int i = 0; i < rounds; i++) {
    _decodeAndParse(text);
  }
  sw.stop();
  final double parseUs = sw.elapsedMicroseconds / rounds;
  print('decode + Position.fromJson  ${parseUs.toStringAsFixed(1)} us/packet');

  // The provider's list bookkeeping: one indexWhere per position.
  final List<api.Position> positions = _decodeAndParse(text);
  sw
    ..reset()
    ..start();
  for (int i = 0; i < rounds; i++) {
    for (final incoming in positions) {
      final int index = positions.indexWhere((pos) => pos.deviceId == incoming.deviceId);
      if (index != -1) positions[index] = incoming;
    }
  }
  sw.stop();
  print('indexWhere bookkeeping      ${(sw.elapsedMicroseconds / rounds).toStringAsFixed(1)} us/packet');
}

List<api.Position> _decodeAndParse(String text) {
  final decoded = json.decode(text) as Map<String, dynamic>;
  final out = <api.Position>[];
  for (final raw in decoded['positions'] as List) {
    final position = api.Position.fromJson(raw as Map<String, dynamic>);
    if (position != null && position.deviceId != null) out.add(position);
  }
  return out;
}
