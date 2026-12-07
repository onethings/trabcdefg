import 'package:flutter_test/flutter_test.dart';
import 'package:trabcdefg/src/utils/ws_packet_meter.dart';

void main() {
  test('a window reports rates over its own elapsed time', () {
    final WsPacketMeter meter = WsPacketMeter(startMs: 1000);
    for (int i = 0; i < 3; i++) {
      meter.record(charLength: 100, decodeMicros: 20);
    }

    // 3 packets in 4 seconds.
    final String? summary = meter.takeSummary(nowMs: 5000);
    expect(summary, isNotNull);
    expect(summary, contains('packets/s=0.8'));
    expect(summary, contains('chars/s=75'));
    expect(summary, contains('avgDecode=20µs'));
    expect(summary, contains('maxDecode=20us'));
    expect(meter.packets, 0);
  });

  test('an empty window reports null and moves the next window start', () {
    final WsPacketMeter meter = WsPacketMeter(startMs: 0);
    expect(meter.takeSummary(nowMs: 2000), isNull);

    meter.record(charLength: 50, decodeMicros: 5);
    // Window began at 2000, so this is one packet in a second.
    final String? summary = meter.takeSummary(nowMs: 3000);
    expect(summary, contains('packets/s=1.0'));
    expect(summary, contains('chars/s=50'));
  });

  test('max decode keeps the worst packet, not the last one', () {
    final WsPacketMeter meter = WsPacketMeter(startMs: 0);
    meter.record(charLength: 10, decodeMicros: 900);
    meter.record(charLength: 10, decodeMicros: 100);

    final String? summary = meter.takeSummary(nowMs: 1000);
    expect(summary, contains('maxDecode=900us'));
    expect(summary, contains('avgDecode=500µs'));
  });
}
