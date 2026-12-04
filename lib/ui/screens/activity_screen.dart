// Activity & sensors: auto-detected sensors, pedometer, GPS walk/run tracking
// and Bluetooth heart-rate devices. Only real sensor values are displayed.
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../core/app_state.dart';
import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../../engines/calc_engine.dart';
import '../../services/sensor_service.dart';
import '../widgets/common.dart';

const sensorLabels = {
  'accelerometer': ['حساس التسارع', 'Accelerometer'],
  'gyroscope': ['الجيروسكوب', 'Gyroscope'],
  'magnetometer': ['البوصلة', 'Magnetometer'],
  'barometer': ['الضغط الجوي', 'Barometer'],
  'gps': ['GPS', 'GPS'],
  'bluetooth': ['Bluetooth', 'Bluetooth'],
  'step_counter': ['عداد الخطوات', 'Step counter'],
  'health_connect': ['Health Connect', 'Health Connect'],
};

class ActivityScreen extends StatefulWidget {
  const ActivityScreen({super.key});
  @override
  State<ActivityScreen> createState() => _ActivityScreenState();
}

class _ActivityScreenState extends State<ActivityScreen> {
  final svc = SensorService();
  SensorReport? report;
  int? bootSteps, startSteps;
  int? hr;
  String? hrName;

  @override
  void initState() {
    super.initState();
    svc.detect().then((r) {
      if (mounted) setState(() => report = r);
    });
  }

  @override
  void dispose() {
    svc.stopSteps();
    super.dispose();
  }

  Future<void> _steps() async {
    final st = await Permission.activityRecognition.request();
    if (!st.isGranted) {
      if (mounted) toast(context, t(context, 'لم يتم منح إذن النشاط البدني', 'Activity permission denied'));
      return;
    }
    final ok = await svc.startSteps((n) => setState(() {
          bootSteps = n;
          startSteps ??= n;
        }));
    if (!ok && mounted) toast(context, t(context, 'عداد الخطوات غير متوفر في هذا الهاتف', 'No step counter on this phone'));
  }

  Future<void> _saveSteps() async {
    if (bootSteps == null || startSteps == null) return;
    final s = AppScope.read(context);
    await s.db.addRecord(s.uid, 'steps', {'count': bootSteps! - startSteps!}, source: 'pedometer');
    setState(() => startSteps = bootSteps);
    if (mounted) toast(context, t(context, 'تم الحفظ', 'Saved'));
  }

  Future<void> _hr() async {
    final res = await svc.scanHr();
    if (!mounted) return;
    if (res.isEmpty) {
      toast(context, t(context, 'لم يُعثر على جهاز نبض يدعم معيار Bluetooth Heart Rate', 'No standard Bluetooth heart-rate device found'));
      return;
    }
    final pick = await showDialog<ScanResult>(
      context: context,
      builder: (d) => SimpleDialog(children: [
        for (final r in res)
          SimpleDialogOption(onPressed: () => Navigator.pop(d, r), child: Text(r.device.platformName.isEmpty ? r.device.remoteId.str : r.device.platformName)),
      ]),
    );
    if (pick == null) return;
    final ok = await svc.connectHr(pick.device, (m) {
      if (mounted) setState(() => hr = (m['bpm'] as num).toInt());
      final s = AppScope.read(context);
      s.db.addRecord(s.uid, 'hr', m, source: 'bluetooth');
    });
    setState(() => hrName = ok ? pick.device.platformName : null);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(t(context, 'النشاط والمستشعرات', 'Activity & sensors'))),
      body: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
        SectionCard(
          title: t(context, 'المستشعرات المكتشفة في هذا الهاتف', 'Sensors detected on this phone'),
          icon: Icons.sensors,
          child: report == null
              ? const LinearProgressIndicator()
              : Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final e in report!.available.entries)
                    Chip(
                      avatar: Icon(e.value == true ? Icons.check_circle : (e.value == null ? Icons.help : Icons.cancel),
                          color: e.value == true ? AmeColors.green : (e.value == null ? Colors.grey : AmeColors.red), size: 18),
                      label: Text(opt(context, sensorLabels, e.key)),
                    ),
                ]),
        ),
        SectionCard(
          title: t(context, 'الخطوات', 'Steps'),
          icon: Icons.directions_walk,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(startSteps == null ? '—' : '${bootSteps! - startSteps!} ${t(context, 'خطوة منذ البدء', 'steps since start')}',
                style: Theme.of(context).textTheme.headlineSmall),
            Wrap(spacing: 8, children: [
              FilledButton(onPressed: _steps, child: Text(t(context, 'بدء العد', 'Start counting'))),
              OutlinedButton(onPressed: _saveSteps, child: Text(t(context, 'حفظ', 'Save'))),
            ]),
          ]),
        ),
        SectionCard(
          title: t(context, 'نشاط خارجي (GPS)', 'Outdoor activity (GPS)'),
          icon: Icons.route,
          child: FilledButton.icon(
            icon: const Icon(Icons.play_arrow),
            label: Text(t(context, 'بدء مشي/جري', 'Start walk/run')),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const WalkTestScreen())),
          ),
        ),
        SectionCard(
          title: t(context, 'نبض القلب (جهاز Bluetooth)', 'Heart rate (Bluetooth device)'),
          icon: Icons.favorite,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(hr == null ? t(context, 'غير متصل — لا يتم عرض أي نبض دون جهاز حقيقي', 'Not connected — no HR is shown without a real device') : '$hr bpm • ${hrName ?? ''}',
                style: Theme.of(context).textTheme.titleLarge),
            FilledButton.tonal(onPressed: _hr, child: Text(t(context, 'بحث واتصال', 'Scan & connect'))),
          ]),
        ),
        if (s.modules['health_connect'] == true)
          const Disclaimer(
              ar: 'لاستيراد الخطوات والنوم ونبض الراحة من الساعات الرياضية استخدم Health Connect من شاشة النوم والاستشفاء.',
              en: 'To import steps, sleep and resting HR from watches, use Health Connect from the Sleep & recovery screen.'),
        const Disclaimer(
            ar: 'لا يعرض التطبيق أي قياسات للضغط أو السكر أو الأكسجين أو الدهون أو الكتلة العضلية من الهاتف؛ فهذه تحتاج أجهزة طبية مخصصة.',
            en: 'The app never shows blood pressure, glucose, SpO₂, body fat or muscle mass from the phone; these require dedicated medical devices.'),
      ]),
    );
  }
}

/// GPS walk/run tracker; with [seconds] it acts as a timed test (6-minute walk)
/// and returns the distance in metres.
class WalkTestScreen extends StatefulWidget {
  final int? seconds;
  const WalkTestScreen({super.key, this.seconds});
  @override
  State<WalkTestScreen> createState() => _WalkTestScreenState();
}

class _WalkTestScreenState extends State<WalkTestScreen> {
  final svc = SensorService();
  double dist = 0;
  final sw = Stopwatch();
  Timer? tk;
  String? err;

  @override
  void dispose() {
    tk?.cancel();
    svc.stopTrack();
    super.dispose();
  }

  Future<void> _start() async {
    final e = await svc.startTrack((d) => setState(() => dist = d));
    if (e != null) {
      setState(() => err = e == 'gps_off' ? t(context, 'خدمة الموقع متوقفة', 'Location is off') : t(context, 'تم رفض إذن الموقع', 'Location permission denied'));
      return;
    }
    sw.start();
    tk = Timer.periodic(const Duration(seconds: 1), (_) {
      if (widget.seconds != null && sw.elapsed.inSeconds >= widget.seconds!) {
        _stop();
      } else {
        setState(() {});
      }
    });
    setState(() {});
  }

  Future<void> _stop() async {
    sw.stop();
    tk?.cancel();
    svc.stopTrack();
    final s = AppScope.read(context);
    final min = sw.elapsed.inSeconds / 60;
    final kg = await s.latestWeight() ?? 70;
    final speedKmh = min > 0 ? dist / 1000 / (min / 60) : 0.0;
    final met = speedKmh >= 8 ? 8.3 : (speedKmh >= 6 ? 5.0 : 3.5);
    if (widget.seconds == null && dist > 0) {
      await s.db.addRecord(s.uid, 'activity', {
        'type': speedKmh >= 7 ? 'run' : 'walk',
        'distance_m': dist.round(),
        'minutes': (min * 10).round() / 10,
        'avg_kmh': (speedKmh * 10).round() / 10,
        'kcal_est': CalcEngine.activityKcal(met, kg, min).round(),
        'track_points': svc.track.length,
      }, source: 'gps');
    }
    if (mounted) Navigator.pop(context, dist);
  }

  @override
  Widget build(BuildContext context) {
    final min = sw.elapsed.inSeconds / 60;
    final pace = dist > 50 ? (min / (dist / 1000)) : null;
    return Scaffold(
      appBar: AppBar(title: Text(widget.seconds == null ? t(context, 'مشي/جري', 'Walk/run') : t(context, 'اختبار المشي 6 دقائق', '6-minute walk test'))),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (err != null) Text(err!, style: const TextStyle(color: AmeColors.red)),
            Text('${dist.round()} m', style: const TextStyle(fontSize: 56, fontWeight: FontWeight.bold, color: AmeColors.green)),
            Text('${sw.elapsed.inMinutes}:${(sw.elapsed.inSeconds % 60).toString().padLeft(2, '0')}'
                '${widget.seconds != null ? ' / ${widget.seconds! ~/ 60}:00' : ''}'),
            Text(pace == null ? '' : '${t(context, 'الوتيرة', 'Pace')}: ${pace.toStringAsFixed(1)} min/km'),
            const SizedBox(height: 8),
            Text(t(context, 'دقة GPS محدودة داخل المباني؛ يُفضل مسار خارجي مستوٍ.', 'GPS accuracy is limited indoors; prefer a flat outdoor route.'),
                style: Theme.of(context).textTheme.bodySmall, textAlign: TextAlign.center),
            const SizedBox(height: 20),
            if (!sw.isRunning)
              FilledButton(onPressed: _start, child: Text(t(context, 'ابدأ', 'Start')))
            else
              FilledButton(style: FilledButton.styleFrom(backgroundColor: AmeColors.red), onPressed: _stop, child: Text(t(context, 'إنهاء', 'Stop'))),
          ]),
        ),
      ),
    );
  }
}
