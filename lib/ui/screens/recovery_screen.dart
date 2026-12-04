import 'package:flutter/material.dart';
import '../../core/app_state.dart';
import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../../engines/progress_engine.dart';
import '../../services/sensor_service.dart';
import '../widgets/charts.dart';
import '../widgets/common.dart';

class RecoveryScreen extends StatefulWidget {
  const RecoveryScreen({super.key});
  @override
  State<RecoveryScreen> createState() => _RecoveryScreenState();
}

class _RecoveryScreenState extends State<RecoveryScreen> {
  final sleep = TextEditingController();
  final rhr = TextEditingController();
  double quality = 3, fatigue = 3, soreness = 3, stress = 3;
  bool restDay = false;

  Future<void> _save() async {
    final s = AppScope.read(context);
    final sh = numOf(sleep);
    if (sh != null && (sh < 0 || sh > 16)) {
      toast(context, t(context, 'ساعات النوم غير منطقية', 'Sleep hours out of range'));
      return;
    }
    final r = numOf(rhr);
    await s.db.addRecord(s.uid, 'daily', {
      if (sh != null) 'sleep_h': sh,
      'sleep_quality': quality.round(),
      'fatigue': fatigue.round(),
      'soreness': soreness.round(),
      'stress': stress.round(),
      if (r != null && r > 25 && r < 150) 'rhr': r,
      'rest_day': restDay,
    });
    if (mounted) toast(context, t(context, 'تم الحفظ', 'Saved'));
    setState(() {});
  }

  Future<void> _import() async {
    final s = AppScope.read(context);
    try {
      final data = await SensorService().importHealth(days: 14);
      if (data == null) {
        if (mounted) toast(context, t(context, 'لم يتم منح الإذن', 'Permission not granted'));
        return;
      }
      var n = 0;
      for (final e in (data['steps'] ?? {}).entries) {
        await s.db.addRecord(s.uid, 'steps', {'count': e.value.round()}, ts: DateTime.parse(e.key), source: 'health_connect');
        n++;
      }
      final days = {...(data['sleep_h'] ?? {}).keys, ...(data['rhr'] ?? {}).keys};
      for (final d in days) {
        await s.db.addRecord(s.uid, 'daily', {
          if (data['sleep_h']?[d] != null) 'sleep_h': (data['sleep_h']![d]! * 10).round() / 10,
          if (data['rhr']?[d] != null) 'rhr': data['rhr']![d]!.round(),
        }, ts: DateTime.parse(d), source: 'health_connect');
        n++;
      }
      if (mounted) toast(context, '${t(context, 'تم استيراد', 'Imported')} $n');
      setState(() {});
    } catch (e) {
      if (mounted) toast(context, '${t(context, 'Health Connect غير متاح', 'Health Connect unavailable')}: $e');
    }
  }

  Widget _slider(String ar, String en, double v, ValueChanged<double> on, {String lowAr = 'منخفض', String highAr = 'مرتفع'}) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${t(context, ar, en)}: ${v.round()}/10'),
          Slider(value: v, min: 1, max: 10, divisions: 9, onChanged: (x) => setState(() => on(x))),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(t(context, 'النوم والاستشفاء', 'Sleep & recovery')), actions: [
        if (s.modules['health_connect'] == true)
          IconButton(tooltip: 'Health Connect', icon: const Icon(Icons.sync), onPressed: _import),
      ]),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: s.db.records(s.uid, 'daily', since: DateTime.now().subtract(const Duration(days: 30))),
        builder: (c, snap) {
          final l = snap.data ?? [];
          final rhrVals = l.map((d) => (d['rhr'] as num?)?.toDouble()).whereType<double>().toList();
          final base = rhrVals.length >= 5 ? rhrVals.reduce((a, b) => a + b) / rhrVals.length : null;
          final today = l.isEmpty
              ? null
              : DailyLog(l.first['ts'] as DateTime,
                  sleepH: (l.first['sleep_h'] as num?)?.toDouble(),
                  fatigue: (l.first['fatigue'] as num?)?.toDouble(),
                  soreness: (l.first['soreness'] as num?)?.toDouble(),
                  stress: (l.first['stress'] as num?)?.toDouble(),
                  restingHr: (l.first['rhr'] as num?)?.toDouble());
          final ready = today != null && DateTime.now().difference(today.date).inHours < 24 ? ProgressEngine.readiness(today, rhrBaseline: base) : null;
          final sleepPts = [
            for (final d in l.reversed)
              if (d['sleep_h'] != null) (d['ts'] as DateTime, (d['sleep_h'] as num).toDouble())
          ];
          return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: StatGrid(children: [
                StatTile(
                    label: t(context, 'الجاهزية للتدريب', 'Training readiness'),
                    value: ready == null ? '—' : '${ready.round()}/100',
                    sub: ready == null
                        ? t(context, 'سجّل بيانات اليوم', 'Log today')
                        : (ready < 50 ? t(context, 'خفّف الشدة أو استرح', 'Go lighter or rest') : (ready < 70 ? t(context, 'شدة متوسطة', 'Moderate') : t(context, 'جاهز', 'Ready'))),
                    color: ready == null ? null : (ready < 50 ? AmeColors.red : (ready < 70 ? AmeColors.amber : AmeColors.green))),
                StatTile(label: t(context, 'نبض الراحة (أساس)', 'Resting HR baseline'), value: base == null ? '—' : base.round().toString(),
                    sub: t(context, 'من جهاز أو إدخال موثوق فقط', 'device / reliable entry only')),
              ]),
            ),
            SectionCard(title: t(context, 'ساعات النوم', 'Sleep hours'), icon: Icons.bedtime, child: TrendChart(sleepPts, color: AmeColors.amber, unit: ' h')),
            SectionCard(
              title: t(context, 'تسجيل اليوم', "Today's log"),
              icon: Icons.edit_note,
              child: Column(children: [
                NumField(t(context, 'ساعات النوم', 'Sleep hours'), sleep, suffix: 'h'),
                _slider('جودة النوم', 'Sleep quality', quality, (v) => quality = v),
                _slider('مستوى التعب', 'Fatigue', fatigue, (v) => fatigue = v),
                _slider('الإجهاد/ألم العضلات بعد التدريب', 'Muscle soreness', soreness, (v) => soreness = v),
                _slider('التوتر', 'Stress', stress, (v) => stress = v),
                NumField(t(context, 'نبض الراحة (اختياري، من جهاز موثوق)', 'Resting HR (optional, reliable device)'), rhr, decimal: false, suffix: 'bpm'),
                SwitchListTile(value: restDay, onChanged: (v) => setState(() => restDay = v), title: Text(t(context, 'يوم راحة', 'Rest day'))),
                FilledButton(onPressed: _save, child: Text(t(context, 'حفظ', 'Save'))),
              ]),
            ),
            const Disclaimer(
                ar: 'الجاهزية مؤشر تقديري (النوم 40%، التعب 25%، الإجهاد العضلي 20%، التوتر 15%) يُستخدم لتعديل شدة التدريب، وليس قياساً طبياً.',
                en: 'Readiness is a heuristic (sleep 40%, fatigue 25%, soreness 20%, stress 15%) used to adjust training intensity — not a medical measurement.'),
          ]);
        },
      ),
    );
  }
}
