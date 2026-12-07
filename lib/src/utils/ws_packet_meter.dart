// lib/src/utils/ws_packet_meter.dart
//
// Counters for the WebSocket decode path, so "should this move to an isolate?"
// has a number behind it instead of a feeling. [WebSocketService] logs a window
// summary every 15 s in debug and profile builds.
//
// The meter is pure: it takes a clock reading, never reads the clock itself.

/// Rolling counters over a fixed window of decoded WebSocket packets.
class WsPacketMeter {
  WsPacketMeter({required int startMs}) : _windowStartMs = startMs;

  int _windowStartMs;
  int _packets = 0;
  int _chars = 0;
  int _decodeMicros = 0;
  int _maxDecodeMicros = 0;

  int get packets => _packets;
  int get chars => _chars;

  /// Records one packet after [json.decode] and the map copy finished.
  void record({required int charLength, required int decodeMicros}) {
    _packets++;
    _chars += charLength;
    _decodeMicros += decodeMicros;
    if (decodeMicros > _maxDecodeMicros) _maxDecodeMicros = decodeMicros;
  }

  /// A one-line summary of the window that just ended, or null when it saw no
  /// packets. Always resets the counters and starts the next window at
  /// [nowMs].
  String? takeSummary({required int nowMs}) {
    final int elapsedMs = nowMs - _windowStartMs;
    if (_packets == 0) {
      _windowStartMs = nowMs;
      return null;
    }

    final double seconds = (elapsedMs > 0 ? elapsedMs : 1) / 1000.0;
    final String summary =
        'packets/s=${(_packets / seconds).toStringAsFixed(1)} '
        'chars/s=${(_chars / seconds).toStringAsFixed(0)} '
        'avgDecode=${(_decodeMicros / _packets).toStringAsFixed(0)}µs '
        'maxDecode=${_maxDecodeMicros}us';

    _packets = 0;
    _chars = 0;
    _decodeMicros = 0;
    _maxDecodeMicros = 0;
    _windowStartMs = nowMs;
    return summary;
  }
}
