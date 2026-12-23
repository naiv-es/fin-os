import 'dart:math';

/// Pure-Dart RFC 9562 Section 5.7 UUIDv7 generator (zero Flutter imports).
///
/// Layout (128 bits):
/// - Bits 0..47:   48-bit big-endian Unix timestamp in UTC milliseconds (`unix_ts_ms`).
/// - Bits 48..51:  Version nibble `0x7`.
/// - Bits 52..63:  12-bit monotonic sequence (`rand_a`) so multiple IDs generated
///                 within the same millisecond sort strictly lexicographically.
/// - Bits 64..65:  RFC variant `0b10` (hex `8`, `9`, `a`, or `b`).
/// - Bits 66..127: 62 bits of cryptographically secure randomness (`Random.secure()`).
class UuidV7 {
  UuidV7._();

  static final Random _rng = Random.secure();
  static int _lastMs = -1;
  static int _seq = 0;

  static final RegExp _uuidV7Regex = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-7[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
  );

  /// Generates a lowercase canonical UUIDv7 string (`8-4-4-4-12`).
  ///
  /// When [timestampMs] is omitted, uses `DateTime.now().toUtc().millisecondsSinceEpoch`.
  /// Multiple calls within the same millisecond are strictly monotonic.
  static String generate({int? timestampMs}) {
    var ms = timestampMs ?? DateTime.now().toUtc().millisecondsSinceEpoch;

    if (timestampMs == null) {
      if (ms > _lastMs) {
        _lastMs = ms;
        // Start each new millisecond in the lower half of the 12-bit counter
        // space to preserve entropy while leaving headroom for rapid bursts.
        _seq = _rng.nextInt(0x800);
      } else {
        // Clock stayed equal or moved slightly backwards: stay monotonic.
        _seq++;
        if (_seq > 0xFFF) {
          _lastMs += 1;
          _seq = _rng.nextInt(0x800);
        }
        ms = _lastMs;
      }
    } else {
      if (ms == _lastMs) {
        _seq++;
        if (_seq > 0xFFF) {
          ms += 1;
          _lastMs = ms;
          _seq = _rng.nextInt(0x800);
        }
      } else if (ms > _lastMs) {
        _lastMs = ms;
        _seq = _rng.nextInt(0x800);
      } else {
        // Backdated deterministic timestamp (e.g. unit test fixture):
        // keep a random 12-bit counter without rewinding global monotonic state.
        return _formatBytes(ms, _rng.nextInt(0x1000));
      }
    }

    return _formatBytes(ms, _seq);
  }

  static String _formatBytes(int ms, int randA) {
    final bytes = List<int>.filled(16, 0);

    // 48-bit big-endian Unix timestamp in ms (bytes 0..5).
    // Uses integer division instead of bit-shifts so Flutter Web (dart2js),
    // which truncates bitwise shifts to 32 bits, preserves the top 16 bits.
    bytes[0] = (ms ~/ 1099511627776) & 0xFF; // 2^40
    bytes[1] = (ms ~/ 4294967296) & 0xFF; // 2^32
    bytes[2] = (ms ~/ 16777216) & 0xFF; // 2^24
    bytes[3] = (ms ~/ 65536) & 0xFF; // 2^16
    bytes[4] = (ms ~/ 256) & 0xFF; // 2^8
    bytes[5] = ms & 0xFF;

    // Version 7 (0b0111) + 12-bit rand_a (bytes 6..7).
    bytes[6] = 0x70 | ((randA ~/ 256) & 0x0F);
    bytes[7] = randA & 0xFF;

    // 64 bits random, with RFC 9562 variant 0b10 in top 2 bits of byte 8.
    for (var i = 8; i < 16; i++) {
      bytes[i] = _rng.nextInt(256);
    }
    bytes[8] = (bytes[8] & 0x3F) | 0x80;

    final buf = StringBuffer();
    for (var i = 0; i < 16; i++) {
      if (i == 4 || i == 6 || i == 8 || i == 10) {
        buf.write('-');
      }
      buf.write(bytes[i].toRadixString(16).padLeft(2, '0'));
    }
    return buf.toString();
  }

  /// Validates canonical lowercase RFC 9562 UUIDv7 format.
  static bool isValid(String value) => _uuidV7Regex.hasMatch(value);

  /// Extracts the 48-bit UTC millisecond timestamp from a valid UUIDv7 string.
  static int? extractTimestampMs(String value) {
    final lower = value.toLowerCase();
    if (!_uuidV7Regex.hasMatch(lower)) return null;
    final hex = lower.replaceAll('-', '').substring(0, 12);
    return int.tryParse(hex, radix: 16);
  }
}
