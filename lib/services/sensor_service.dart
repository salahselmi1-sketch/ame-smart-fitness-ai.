// AME Sensor Engine — device capability detection & data collection.
// Only real sensor data is shown; unavailable sensors are reported as such.
import 'dart:async';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:geolocator/geolocator.dart';
import 'package:health/health.dart';
import 'package:pedometer/pedometer.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:sensors_plus/sensors_plus.dart';
import '../engines/sensor_math.dart';

class SensorReport {
  final Map<String, bool?> available; // null = not checked / unknown
  const SensorReport(this.available);
}

class SensorService {
  Future<bool> _probe<T>(Stream<T> s) async {
    try {
      await s.first.timeout(const Duration(milliseconds: 1500));
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Detect what this phone actually provides.
  Future<SensorReport> detect() async {
    final r = <String, bool?>{};
    r['accelerometer'] = await _probe(accelerometerEventStream());
    r['gyroscope'] = await _probe(gyroscopeEventStream());
    r['magnetometer'] = await _probe(magnetometerEventStream());
    r['barometer'] = await _probe(barometerEventStream());
    try {
      r['gps'] = await Geolocator.isLocationServiceEnabled();
    } catch (_) {
      r['gps'] = false;
    }
    try {
      r['bluetooth'] = await FlutterBluePlus.isSupported;
    } catch (_) {
      r['bluetooth'] = false;
    }
    final ar = await Permission.activityRecognition.status;
    r['step_counter'] = ar.isGranted ? await _probe(Pedometer.stepCountStream) : null;
    try {
      final st = await Health().getHealthConnectSdkStatus();
      r['health_connect'] = st == HealthConnectSdkStatus.sdkAvailable;
    } catch (_) {
      r['health_connect'] = false;
    }
    return SensorReport(r);
  }

  // ---------------- steps
  StreamSubscription<StepCount>? _stepSub;
  Future<bool> startSteps(void Function(int totalSinceBoot) onSteps) async {
    final p = await Permission.activityRecognition.request();
    if (!p.isGranted) return false;
    _stepSub = Pedometer.stepCountStream.listen((e) => onSteps(e.steps), onError: (_) {});
    return true;
  }

  void stopSteps() => _stepSub?.cancel();

  // ---------------- GPS activity
  StreamSubscription<Position>? _gpsSub;
  final List<Map<String, double>> track = [];
  Future<String?> startTrack(void Function(double distanceM) onUpdate) async {
    if (!await Geolocator.isLocationServiceEnabled()) return 'gps_off';
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
    if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) return 'denied';
    track.clear();
    _gpsSub = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 3),
    ).listen((p) {
      track.add({
        'lat': p.latitude,
        'lon': p.longitude,
        'acc': p.accuracy,
        't': p.timestamp.millisecondsSinceEpoch.toDouble(),
      });
      onUpdate(trackDistanceM(track));
    });
    return null;
  }

  void stopTrack() => _gpsSub?.cancel();

  // ---------------- Bluetooth heart-rate (standard GATT 0x180D / 0x2A37)
  BluetoothDevice? hrDevice;
  // Last value from a connected Bluetooth HR device (never estimated).
  static int? lastHr;
  static DateTime? lastHrAt;

  /// Latest HR from a connected device within the last 2 minutes, else null.
  Future<int?> latestHeartRate() async {
    if (lastHr == null || lastHrAt == null) return null;
    return DateTime.now().difference(lastHrAt!).inMinutes < 2 ? lastHr : null;
  }
  StreamSubscription<List<int>>? _hrSub;

  Future<List<ScanResult>> scanHr({Duration timeout = const Duration(seconds: 8)}) async {
    await Permission.bluetoothScan.request();
    await Permission.bluetoothConnect.request();
    final results = <ScanResult>[];
    final sub = FlutterBluePlus.onScanResults.listen((r) {
      for (final x in r) {
        if (!results.any((y) => y.device.remoteId == x.device.remoteId)) results.add(x);
      }
    });
    await FlutterBluePlus.startScan(withServices: [Guid('180D')], timeout: timeout);
    await FlutterBluePlus.isScanning.where((s) => s == false).first;
    await sub.cancel();
    return results;
  }

  Future<bool> connectHr(BluetoothDevice d, void Function(Map<String, dynamic> m) onHr) async {
    await d.connect(timeout: const Duration(seconds: 12));
    hrDevice = d;
    final services = await d.discoverServices();
    for (final s in services) {
      if (s.uuid == Guid('180D')) {
        for (final c in s.characteristics) {
          if (c.uuid == Guid('2A37')) {
            await c.setNotifyValue(true);
            _hrSub = c.onValueReceived.listen((v) {
              final m = parseHeartRateMeasurement(v);
              if (m != null) {
                lastHr = (m['bpm'] as num?)?.toInt();
                lastHrAt = DateTime.now();
                onHr(m);
              }
            });
            return true;
          }
        }
      }
    }
    return false;
  }

  Future<void> disconnectHr() async {
    await _hrSub?.cancel();
    await hrDevice?.disconnect();
    hrDevice = null;
  }

  // ---------------- Health Connect import
  static const _types = [
    HealthDataType.STEPS,
    HealthDataType.HEART_RATE,
    HealthDataType.RESTING_HEART_RATE,
    HealthDataType.SLEEP_SESSION,
  ];

  /// Returns imported daily aggregates: {steps:{date:count}, rhr:{date:bpm}, sleep_h:{date:h}}
  Future<Map<String, Map<String, double>>?> importHealth({int days = 14}) async {
    final h = Health();
    await h.configure();
    final ok = await h.requestAuthorization(_types,
        permissions: _types.map((_) => HealthDataAccess.READ).toList());
    if (!ok) return null;
    final end = DateTime.now();
    final start = end.subtract(Duration(days: days));
    final pts = await h.getHealthDataFromTypes(types: _types, startTime: start, endTime: end);
    final steps = <String, double>{}, rhr = <String, double>{}, sleep = <String, double>{};
    final rhrN = <String, int>{};
    for (final p in h.removeDuplicates(pts)) {
      final d = p.dateFrom.toIso8601String().substring(0, 10);
      final v = p.value;
      final num? n = v is NumericHealthValue ? v.numericValue : null;
      switch (p.type) {
        case HealthDataType.STEPS:
          if (n != null) steps[d] = (steps[d] ?? 0) + n.toDouble();
          break;
        case HealthDataType.RESTING_HEART_RATE:
          if (n != null) {
            rhr[d] = (rhr[d] ?? 0) + n.toDouble();
            rhrN[d] = (rhrN[d] ?? 0) + 1;
          }
          break;
        case HealthDataType.SLEEP_SESSION:
          final hours = p.dateTo.difference(p.dateFrom).inMinutes / 60.0;
          final dd = p.dateTo.toIso8601String().substring(0, 10);
          sleep[dd] = (sleep[dd] ?? 0) + hours;
          break;
        default:
          break;
      }
    }
    for (final k in rhr.keys.toList()) {
      rhr[k] = (rhr[k]! / rhrN[k]!).roundToDouble();
    }
    return {'steps': steps, 'rhr': rhr, 'sleep_h': sleep};
  }
}
