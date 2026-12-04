// Physical & functional tests. Each test declares how it is measured:
// camera (on-device pose), manual timer, manual entry, device (GPS/HR) or
// questionnaire. Results are saved and compared over time.
import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/app_state.dart';
import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../../services/sensor_service.dart';
import '../widgets/common.dart';
import 'activity_screen.dart';
import 'camera_coach_screen.dart';
import 'posture_screen.dart';

const methodLabels = {
  'camera': ['بالكاميرا', 'Camera'],
  'camera_photo': ['صورة بالكاميرا', 'Camera photo'],
  'manual_timer': ['مؤقت يدوي', 'Manual timer'],
  'manual': ['إدخال يدوي', 'Manual entry'],
  'device': ['جهاز/مستشعر', 'Device / sensor'],
  'questionnaire': ['استبيان', 'Questionnaire'],
};

/// 30-s chair stand "below average" thresholds (CDC STEADI, from Rikli & Jones).
/// [ageFrom, ageTo, male, female]
const chairStandBelowAvg = [
  [60, 64, 14, 12], [65, 69, 12, 11], [70, 74, 12, 10], [75, 79, 11, 10],
  [80, 84, 10, 9], [85, 89, 8, 8], [90, 94, 7, 4],
];

String? chairStandNote(BuildContext c, int age, bool male, num reps) {
  for (final r in chairStandBelowAvg) {
    if (age >= r[0] && age <= r[1]) {
      final th = male ? r[2] : r[3];
      return reps < th
          ? t(c, 'أقل من المتوسط لعمرك (< $th) — مؤشر على زيادة خطر السقوط حسب STEADI؛ يُنصح بمراجعة المختص.',
              'Below average for age (< $th) — STEADI indicator of fall risk; consult a specialist.')
          : t(c, 'ضمن المتوسط أو أعلى لعمرك (≥ $th).', 'Average or above for age (≥ $th).');
    }
  }
  return null;
}

class TestsScreen extends StatefulWidget {
  const TestsScreen({super.key});
  @override
  State<TestsScreen> createState() => _TestsScreenState();
}

class _TestsScreenState extends State<TestsScreen> {
  Future<void> _save(Map<String, dynamic> test, num value, {Map<String, dynamic> extra = const {}}) async {
    final s = AppScope.read(context);
    await s.db.addRecord(s.uid, 'test', {'test_id': test['id'], 'value': value, 'unit': test['unit'], 'method': test['method'], ...extra});
    if (!mounted) return;
    var msg = '${t(context, 'تم حفظ النتيجة', 'Result saved')}: $value ${test['unit']}';
    if (test['id'] == 'chair_stand_30s') {
      final n = chairStandNote(context, s.age, s.profile?['sex'] != 'female', value);
      if (n != null) msg = '$msg\n$n';
    }
    await showDialog(context: context, builder: (d) => AlertDialog(content: Text(msg), actions: [FilledButton(onPressed: () => Navigator.pop(d), child: const Text('OK'))]));
    setState(() {});
  }

  Future<void> _run(Map<String, dynamic> test) async {
    final s = AppScope.read(context);
    final method = test['method'] as String;
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(isAr(d) ? test['name_ar'] as String : test['name_en'] as String),
        content: Text('${test['instructions_ar'] ?? ''}\n\n${t(d, 'المرجع', 'Reference')}: ${test['reference']}\n\n'
            '${t(d, 'توقف فوراً عند الألم أو الدوار. وجود مرافق مستحسن لكبار السن.', 'Stop immediately with pain or dizziness. A helper is advised for older adults.')}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(t(d, 'إلغاء', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(t(d, 'ابدأ', 'Start'))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    switch (method) {
      case 'camera':
        final rule = test['camera_rule'] as String;
        final res = await Navigator.of(context).push<Map<String, dynamic>>(MaterialPageRoute(
            builder: (_) => CameraCoachScreen(ruleId: rule, sets: 1, durationS: test['duration_s'] as int?, testMode: true)));
        if (res == null) return;
        if (res['mode'] == 'rom') {
          final better = test['better'];
          final l = better == 'lower' ? res['left_min'] : res['left_max'];
          final r = better == 'lower' ? res['right_min'] : res['right_max'];
          if (l == null && r == null) {
            if (mounted) toast(context, t(context, 'لم يُلتقط المفصل بوضوح', 'Joint not captured clearly'));
            return;
          }
          final v = [l, r].whereType<num>().fold<num>(better == 'lower' ? 999 : 0, (a, b) => better == 'lower' ? (b < a ? b : a) : (b > a ? b : a));
          await _save(test, v.round(), extra: {'left': l, 'right': r, 'asymmetry_deg': (l != null && r != null) ? ((l as num) - (r as num)).abs().round() : null});
        } else if (res['mode'] == 'hold') {
          await _save(test, (res['total_hold_s'] as num).round());
        } else {
          await _save(test, res['total_reps'] as int);
        }
        break;
      case 'camera_photo':
        await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PostureScreen()));
        break;
      case 'manual_timer':
        final secs = await Navigator.of(context).push<int>(MaterialPageRoute(builder: (_) => _TimerTest(limit: test['duration_s'] as int?)));
        if (secs != null) await _save(test, secs);
        break;
      case 'questionnaire':
        final score = await _adl();
        if (score != null) await _save(test, score);
        break;
      case 'device':
        if (test['id'] == 'six_min_walk') {
          final m = await Navigator.of(context).push<double>(MaterialPageRoute(builder: (_) => const WalkTestScreen(seconds: 360)));
          if (m != null) await _save(test, m.round());
        } else {
          final hr = await SensorService().latestHeartRate();
          if (!mounted) return;
          if (hr == null) {
            toast(context, t(context, 'لا يوجد جهاز نبض متصل. صِل حزام/ساعة نبض من شاشة النشاط، أو أدخل القيمة يدوياً من جهاز موثوق.',
                'No HR device connected. Connect a strap/watch in Activity, or enter a value from a reliable device.'));
            final v = await promptText(context, t(context, 'النبض من جهاز موثوق (نبضة/دقيقة)', 'HR from a reliable device (bpm)'));
            final n = int.tryParse(v ?? '');
            if (n != null && n > 25 && n < 220) await _save(test, n, extra: {'source': 'manual_device'});
          } else {
            await _save(test, hr, extra: {'source': 'bluetooth'});
          }
        }
        break;
      default:
        final v = await promptText(context, '${t(context, 'النتيجة', 'Result')} (${test['unit']})');
        final n = double.tryParse((v ?? '').replaceAll(',', '.'));
        if (n != null) await _save(test, n);
    }
    s.refresh();
  }

  Future<int?> _adl() async {
    final s = AppScope.read(context);
    final items = (s.testsData['adl_items'] as List).cast<Map>();
    final ans = <String, int>{};
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => AlertDialog(
          title: Text(t(d, 'الأنشطة اليومية (0 = لا أستطيع، 2 = مستقل)', 'Daily activities (0 = cannot, 2 = independent)')),
          content: SingleChildScrollView(
            child: Column(children: [
              for (final it in items)
                ListTile(
                  title: Text(isAr(d) ? it['ar'] as String : (it['en'] ?? it['id']) as String),
                  subtitle: SegmentedButton<int>(
                    segments: const [ButtonSegment(value: 0, label: Text('0')), ButtonSegment(value: 1, label: Text('1')), ButtonSegment(value: 2, label: Text('2'))],
                    selected: {ans[it['id']] ?? 2},
                    onSelectionChanged: (v) => set(() => ans[it['id'] as String] = v.first),
                  ),
                ),
            ]),
          ),
          actions: [FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(t(d, 'حفظ', 'Save')))],
        ),
      ),
    );
    if (ok != true) return null;
    final total = items.fold<int>(0, (a, it) => a + (ans[it['id']] ?? 2));
    return (total / (items.length * 2) * 100).round();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final tests = (s.testsData['tests'] as List).cast<Map<String, dynamic>>();
    return Scaffold(
      appBar: AppBar(title: Text(t(context, 'الاختبارات البدنية والوظيفية', 'Physical & functional tests'))),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: s.db.records(s.uid, 'test'),
        builder: (c, snap) {
          final hist = snap.data ?? [];
          return ListView(children: [
            const Disclaimer(
                ar: 'كل اختبار يوضح طريقة قياسه. ما لا يمكن قياسه بالكاميرا يحتاج إدخالاً يدوياً أو جهازاً خارجياً أو تقييماً متخصصاً.',
                en: 'Each test states how it is measured. What the camera cannot measure needs manual entry, an external device, or a specialist.'),
            for (final tst in tests)
              () {
                final h = hist.where((x) => x['test_id'] == tst['id']).toList();
                final last = h.isEmpty ? null : h.first;
                final prev = h.length > 1 ? h[1] : null;
                String trend = '';
                if (last != null && prev != null) {
                  final dv = (last['value'] as num) - (prev['value'] as num);
                  final better = tst['better'] == 'higher' ? dv > 0 : (tst['better'] == 'lower' ? dv < 0 : null);
                  trend = ' ${dv >= 0 ? '+' : ''}${dv.toStringAsFixed(dv is int ? 0 : 1)} ${better == null ? '' : (better ? '▲' : '▼')}';
                }
                return ListTile(
                  leading: Icon(tst['method'].toString().startsWith('camera') ? Icons.videocam : Icons.assignment, color: AmeColors.green),
                  title: Text(isAr(context) ? tst['name_ar'] as String : tst['name_en'] as String),
                  subtitle: Text('${opt(context, methodLabels, tst['method'] as String)}'
                      '${last == null ? '' : ' • ${t(context, 'آخر نتيجة', 'Last')}: ${last['value']} ${tst['unit']}$trend'}'),
                  trailing: const Icon(Icons.play_circle),
                  onTap: () => _run(tst),
                );
              }(),
          ]);
        },
      ),
    );
  }
}

class _TimerTest extends StatefulWidget {
  final int? limit;
  const _TimerTest({this.limit});
  @override
  State<_TimerTest> createState() => _TimerTestState();
}

class _TimerTestState extends State<_TimerTest> {
  final sw = Stopwatch();
  Timer? tk;
  @override
  void dispose() {
    tk?.cancel();
    super.dispose();
  }

  void _stop() {
    sw.stop();
    tk?.cancel();
    Navigator.pop(context, sw.elapsed.inSeconds);
  }

  @override
  Widget build(BuildContext context) {
    final sec = sw.elapsed.inMilliseconds / 1000;
    return Scaffold(
      appBar: AppBar(title: Text(t(context, 'مؤقت الاختبار', 'Test timer'))),
      body: Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(sec.toStringAsFixed(1), style: const TextStyle(fontSize: 72, fontWeight: FontWeight.bold, color: AmeColors.green)),
          if (widget.limit != null) Text('${t(context, 'الحد الأقصى', 'Max')}: ${widget.limit}s'),
          const SizedBox(height: 20),
          if (!sw.isRunning)
            FilledButton(
              onPressed: () {
                sw.start();
                tk = Timer.periodic(const Duration(milliseconds: 100), (_) {
                  if (widget.limit != null && sw.elapsed.inSeconds >= widget.limit!) {
                    _stop();
                  } else {
                    setState(() {});
                  }
                });
                setState(() {});
              },
              child: Text(t(context, 'ابدأ', 'Start')),
            )
          else
            FilledButton(style: FilledButton.styleFrom(backgroundColor: AmeColors.red), onPressed: _stop, child: Text(t(context, 'إيقاف', 'Stop'))),
        ]),
      ),
    );
  }
}
