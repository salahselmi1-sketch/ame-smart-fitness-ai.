// AME Sensor Engine — pure parsing/maths (testable without devices).
import 'dart:math' as math;

/// Parse a Bluetooth SIG Heart Rate Measurement characteristic (0x2A37).
/// Returns null if the payload is malformed.
Map<String, dynamic>? parseHeartRateMeasurement(List<int> data) {
  if (data.isEmpty) return null;
  final flags = data[0];
  final is16 = (flags & 0x01) != 0;
  final contactSupported = (flags & 0x04) != 0;
  final contact = (flags & 0x02) != 0;
  final energyPresent = (flags & 0x08) != 0;
  final rrPresent = (flags & 0x10) != 0;
  var i = 1;
  int bpm;
  if (is16) {
    if (data.length < 3) return null;
    bpm = data[1] | (data[2] << 8);
    i = 3;
  } else {
    if (data.length < 2) return null;
    bpm = data[1];
    i = 2;
  }
  int? energy;
  if (energyPresent) {
    if (data.length < i + 2) return null;
    energy = data[i] | (data[i + 1] << 8);
    i += 2;
  }
  final rr = <double>[];
  if (rrPresent) {
    while (i + 1 < data.length) {
      rr.add((data[i] | (data[i + 1] << 8)) / 1024.0 * 1000.0); // ms
      i += 2;
    }
  }
  return {
    'bpm': bpm,
    'contact': contactSupported ? contact : null,
    'energy_kj': energy,
    'rr_ms': rr.map((v) => (v * 10).roundToDouble() / 10).toList(),
  };
}

/// Great-circle distance in metres (haversine, R = 6 371 000 m).
double haversineM(double lat1, double lon1, double lat2, double lon2) {
  const r = 6371000.0;
  double rad(double d) => d * math.pi / 180;
  final dLat = rad(lat2 - lat1), dLon = rad(lon2 - lon1);
  final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(rad(lat1)) * math.cos(rad(lat2)) * math.sin(dLon / 2) * math.sin(dLon / 2);
  return 2 * r * math.asin(math.sqrt(a));
}

/// Track distance, ignoring points with accuracy worse than [maxAccuracyM]
/// and jumps implying speed > [maxSpeedMs] (GPS spikes).
double trackDistanceM(List<Map<String, double>> pts,
    {double maxAccuracyM = 25, double maxSpeedMs = 12}) {
  double d = 0;
  Map<String, double>? prev;
  for (final p in pts) {
    if ((p['acc'] ?? 0) > maxAccuracyM) continue;
    if (prev != null) {
      final seg = haversineM(prev['lat']!, prev['lon']!, p['lat']!, p['lon']!);
      final dt = (p['t']! - prev['t']!) / 1000.0;
      if (dt > 0 && seg / dt > maxSpeedMs) continue;
      d += seg;
    }
    prev = p;
  }
  return (d * 10).roundToDouble() / 10;
}

/// Pace in min/km (null if distance is zero).
double? paceMinPerKm(double distanceM, double seconds) =>
    distanceM <= 0 ? null : ((seconds / 60) / (distanceM / 1000) * 100).roundToDouble() / 100;

/// Step-length distance estimate when GPS is unavailable:
/// step length ≈ 0.415 × height (men) / 0.413 × height (women).
double stepDistanceM(int steps, double heightCm, {bool male = true}) =>
    ((steps * heightCm / 100 * (male ? 0.415 : 0.413)) * 10).roundToDouble() / 10;
