import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import '../../core/app_state.dart';
import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../../engines/reporting_engine.dart';
import '../../services/io_service.dart';
import '../widgets/charts.dart';
import '../widgets/common.dart';

const measureKeys = {
  'waist_cm': ['الخصر', 'Waist'], 'abdomen_cm': ['البطن', 'Abdomen'], 'chest_cm': ['الصدر', 'Chest'],
  'arm_cm': ['الذراع', 'Arm'], 'thigh_cm': ['الفخذ', 'Thigh'], 'calf_cm': ['الساق', 'Calf'],
};

class ProgressScreen extends StatefulWidget {
  const ProgressScreen({super.key});
  @override
  State<ProgressScreen> createState() => _ProgressScreenState();
}

class _ProgressScreenState extends State<ProgressScreen> {
  int rangeDays = 30;

  Future<void> _addWeight() async {
    final s = AppScope.read(context);
    final v = await promptText(context, t(context, 'الوزن (كغ)', 'Weight (kg)'));
    final kg = double.tryParse((v ?? '').replaceAll(',', '.'));
    if (kg == null || kg < 25 || kg > 300) return;
    await s.db.addRecord(s.uid, 'weight', {'kg': kg});
    setState(() {});
  }

  Future<void> _addMeasures() async {
    final s = AppScope.read(context);
    final c = {for (final k in measureKeys.keys) k: TextEditingController()};
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(t(d, 'قياسات محيط الجسم (سم)', 'Body circumferences (cm)')),
        content: SingleChildScrollView(child: Column(children: [for (final k in measureKeys.keys) NumField(opt(d, measureKeys, k), c[k]!, suffix: 'cm')])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(t(d, 'إلغاء', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(t(d, 'حفظ', 'Save'))),
        ],
      ),
    );
    if (ok != true) return;
    final data = <String, dynamic>{};
    for (final e in c.entries) {
      final v = numOf(e.value);
      if (v != null && v > 10 && v < 250) data[e.key] = v;
    }
    if (data.isNotEmpty) await s.db.addRecord(s.uid, 'measure', data);
    setState(() {});
  }

  Future<void> _addPhoto() async {
    final s = AppScope.read(context);
    final ok = await confirm(context,
        t(context, 'تُحفظ الصور داخل التطبيق فقط على هذا الهاتف، ولا تُرفع إلى أي خادم، ويمكنك حذفها في أي وقت. متابعة؟',
            'Photos are stored only inside the app on this phone, never uploaded, and you can delete them anytime. Continue?'));
    if (!ok) return;
    final x = await ImagePicker().pickImage(source: ImageSource.camera, imageQuality: 80, maxWidth: 1400);
    if (x == null) return;
    final dir = await getApplicationDocumentsDirectory();
    final pd = Directory('${dir.path}/progress_photos');
    if (!pd.existsSync()) pd.createSync(recursive: true);
    final dest = File('${pd.path}/${DateTime.now().millisecondsSinceEpoch}.jpg');
    await File(x.path).copy(dest.path);
    await s.db.addPhoto(s.uid, 'front', dest.path);
    setState(() {});
  }

  Future<void> _export(String kind) async {
    final s = AppScope.read(context);
    final since = DateTime.now().subtract(Duration(days: rangeDays));
    final w = await s.db.records(s.uid, 'weight', since: since);
    final m = await s.db.records(s.uid, 'measure', since: since);
    final sets = await s.db.records(s.uid, 'workout_set', since: since);
    final sess = await s.db.records(s.uid, 'session', since: since);
    final tests = await s.db.records(s.uid, 'test', since: since);
    String d(Map r) => (r['ts'] as DateTime).toIso8601String().substring(0, 16);
    final tables = [
      ReportTable('weight', ['date', 'kg', 'source'], [for (final r in w) [d(r), r['kg'], r['source']]]),
      ReportTable('measurements', ['date', ...measureKeys.keys], [for (final r in m) [d(r), for (final k in measureKeys.keys) r[k]]]),
      ReportTable('sets', ['date', 'exercise', 'reps', 'load_kg', 'rir', 'source'],
          [for (final r in sets) [d(r), r['exercise_id'], r['reps'], r['load'], r['rir'], r['source']]]),
      ReportTable('sessions', ['date', 'template', 'minutes', 'rpe', 'session_load', 'kcal_est'],
          [for (final r in sess) [d(r), r['template'], r['minutes'], r['rpe'], r['session_load'], r['kcal_est']]]),
      ReportTable('tests', ['date', 'test', 'value', 'unit'], [for (final r in tests) [d(r), r['test_id'], r['value'], r['unit']]]),
    ];
    final ts = DateTime.now().toIso8601String().substring(0, 10);
    File f;
    if (kind == 'csv') {
      f = await IoService.saveBytes('ame_sets_$ts.csv', ReportingEngine.csv(tables[2]));
      for (final tb in [tables[0], tables[1], tables[3], tables[4]]) {
        await IoService.saveBytes('ame_${tb.title}_$ts.csv', ReportingEngine.csv(tb));
      }
    } else if (kind == 'xlsx') {
      f = await IoService.saveBytes('ame_report_$ts.xlsx', ReportingEngine.xlsx(tables));
    } else {
      final tg = await s.targets();
      final ar = s.locale.languageCode == 'ar';
      f = await IoService.saveBytes(
          'ame_report_$ts.pdf',
          await ReportingEngine.pdf(
            title: 'AME Smart Fitness AI — ${ar ? 'تقرير التقدم' : 'Progress report'}',
            paragraphs: [
              '${ar ? 'المستخدم' : 'User'}: ${s.profile?['name'] ?? ''}',
              '${ar ? 'الفترة' : 'Period'}: $rangeDays ${ar ? 'يوماً' : 'days'}',
              if (tg != null) 'BMI ${tg['bmi']} • BMR ${tg['bmr']} (${tg['bmr_formula']}) • TDEE ${tg['tdee']} • kcal ${tg['kcal']} • P ${tg['protein']} g',
            ],
            tables: tables,
            fontData: await IoService.arabicFont(),
            rtl: ar,
            disclaimer: ar
                ? 'جميع القيم تقديرية لأغراض المتابعة الرياضية وليست قياسات سريرية.'
                : 'All values are estimates for training follow-up, not clinical measurements.',
          ));
    }
    await s.db.audit(s.actor, 'report_export', kind);
    await IoService.share(f, text: 'AME Smart Fitness AI');
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final since = DateTime.now().subtract(Duration(days: rangeDays));
    return Scaffold(
      appBar: AppBar(title: Text(t(context, 'التقارير ومتابعة التطور', 'Reports & progress')), actions: [
        PopupMenuButton<String>(
          icon: const Icon(Icons.ios_share),
          onSelected: _export,
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'pdf', child: Text('PDF')),
            PopupMenuItem(value: 'csv', child: Text('CSV')),
            PopupMenuItem(value: 'xlsx', child: Text('Excel (.xlsx)')),
          ],
        ),
      ]),
      body: FutureBuilder(
        future: Future.wait([
          s.db.records(s.uid, 'weight', since: since),
          s.db.records(s.uid, 'measure', since: since),
          s.db.records(s.uid, 'session', since: since),
          s.db.records(s.uid, 'steps', since: since),
          s.db.records(s.uid, 'meal', since: since),
          s.db.records(s.uid, 'fault', since: since),
          s.db.records(s.uid, 'test', since: DateTime.now().subtract(const Duration(days: 730))),
          s.db.photos(s.uid),
          s.metrics(),
        ]),
        builder: (c, snap) {
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final d = snap.data!;
          final w = (d[0] as List<Map<String, dynamic>>).reversed.toList();
          final meas = (d[1] as List<Map<String, dynamic>>).reversed.toList();
          final sess = d[2] as List<Map<String, dynamic>>;
          final steps = (d[3] as List<Map<String, dynamic>>).reversed.toList();
          final meals = d[4] as List<Map<String, dynamic>>;
          final faults = d[5] as List<Map<String, dynamic>>;
          final tests = d[6] as List<Map<String, dynamic>>;
          final photos = d[7] as List<Map<String, Object?>>;
          final m = d[8] as Map<String, dynamic>;
          final faultCounts = <String, int>{};
          for (final f in faults) {
            faultCounts['${f['code']}'] = (faultCounts['${f['code']}'] ?? 0) + 1;
          }
          final kcalByDay = <String, double>{};
          for (final meal in meals) {
            final day = (meal['ts'] as DateTime).toIso8601String().substring(0, 10);
            final f = s.foods.where((x) => x.id == meal['food_id']);
            if (f.isEmpty) continue;
            kcalByDay[day] = (kcalByDay[day] ?? 0) + f.first.kcal * (meal['grams'] as num) / 100;
          }
          final kcalPts = kcalByDay.entries.map((e) => (DateTime.parse(e.key), e.value)).toList()..sort((a, b) => a.$1.compareTo(b.$1));
          return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
            Padding(
              padding: const EdgeInsets.all(8),
              child: SegmentedButton<int>(
                segments: [
                  ButtonSegment(value: 7, label: Text(t(context, 'أسبوع', 'Week'))),
                  ButtonSegment(value: 30, label: Text(t(context, 'شهر', 'Month'))),
                  ButtonSegment(value: 90, label: Text(t(context, '3 أشهر', '3 mo'))),
                  ButtonSegment(value: 365, label: Text(t(context, 'سنة', 'Year'))),
                ],
                selected: {rangeDays},
                onSelectionChanged: (v) => setState(() => rangeDays = v.first),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: StatGrid(children: [
                StatTile(label: t(context, 'الوزن الحالي', 'Current weight'), value: w.isEmpty ? '—' : '${w.last['kg']} kg',
                    sub: w.length < 2 ? null : '${t(context, 'السابق', 'prev')} ${w[w.length - 2]['kg']}'),
                StatTile(label: t(context, 'معدل التغير', 'Rate'), value: m['weight_rate_pct_week'] == null ? '—' : '${m['weight_rate_pct_week']}%/${t(context, 'أسبوع', 'wk')}'),
                StatTile(label: t(context, 'الالتزام', 'Adherence'), value: m['adherence_pct_14d'] == null ? '—' : '${m['adherence_pct_14d']}%', color: AmeColors.amber),
                StatTile(label: t(context, 'الجلسات', 'Sessions'), value: '${sess.length}',
                    sub: '${sess.fold<int>(0, (a, x) => a + ((x['minutes'] as num?)?.toInt() ?? 0))} ${t(context, 'دقيقة', 'min')}'),
                StatTile(label: t(context, 'اتجاه القوة', 'Strength trend'), value: m['e1rm_trend_pct_week'] == null ? '—' : '${m['e1rm_trend_pct_week']}%/${t(context, 'أسبوع', 'wk')}'),
                StatTile(label: t(context, 'الأخطاء الحركية', 'Movement faults'), value: '${faults.length}', color: AmeColors.red),
              ]),
            ),
            SectionCard(
              title: t(context, 'الوزن', 'Weight'),
              icon: Icons.monitor_weight,
              trailing: IconButton(icon: const Icon(Icons.add), onPressed: _addWeight),
              child: TrendChart([for (final x in w) (x['ts'] as DateTime, (x['kg'] as num).toDouble())], unit: ' kg'),
            ),
            SectionCard(
              title: t(context, 'محيط الجسم', 'Body measurements'),
              icon: Icons.straighten,
              trailing: IconButton(icon: const Icon(Icons.add), onPressed: _addMeasures),
              child: meas.isEmpty
                  ? Text(t(context, 'لا توجد قياسات', 'No measurements'))
                  : Column(children: [
                      for (final k in measureKeys.keys)
                        if (meas.any((x) => x[k] != null))
                          ListTile(
                            dense: true,
                            title: Text(opt(context, measureKeys, k)),
                            trailing: Text(() {
                              final v = meas.where((x) => x[k] != null).toList();
                              final delta = (v.last[k] as num) - (v.first[k] as num);
                              return '${v.last[k]} cm (${delta >= 0 ? '+' : ''}${delta.toStringAsFixed(1)})';
                            }()),
                          ),
                    ]),
            ),
            SectionCard(title: t(context, 'الخطوات', 'Steps'), icon: Icons.directions_walk,
                child: TrendChart([for (final x in steps) (x['ts'] as DateTime, (x['count'] as num).toDouble())], color: AmeColors.amber)),
            SectionCard(title: t(context, 'السعرات المسجلة', 'Logged calories'), icon: Icons.restaurant, child: TrendChart(kcalPts, color: AmeColors.amber)),
            SectionCard(
              title: t(context, 'الأخطاء الحركية المتكررة', 'Repeated movement faults'),
              icon: Icons.report,
              child: SimpleBars([for (final e in faultCounts.entries) (faultText(context, s.poseRules, e.key).split(' ').take(2).join(' '), e.value.toDouble())],
                  color: AmeColors.red),
            ),
            SectionCard(
              title: t(context, 'نتائج الاختبارات', 'Test results'),
              icon: Icons.assessment,
              child: Column(children: [
                for (final id in {for (final x in tests) x['test_id'] as String})
                  () {
                    final l = tests.where((x) => x['test_id'] == id).toList().reversed.toList();
                    final first = l.first['value'], last = l.last['value'];
                    return ListTile(
                      dense: true,
                      title: Text(id),
                      subtitle: Text('${l.length} ${t(context, 'مرات', 'times')}'),
                      trailing: Text('$first → $last ${l.last['unit'] ?? ''}'),
                    );
                  }(),
                if (tests.isEmpty) Text(t(context, 'لا توجد اختبارات', 'No tests yet')),
              ]),
            ),
            SectionCard(
              title: t(context, 'صور قبل وبعد (خاصة)', 'Before / after photos (private)'),
              icon: Icons.photo_library,
              trailing: IconButton(icon: const Icon(Icons.add_a_photo), onPressed: _addPhoto),
              child: photos.length < 1
                  ? Text(t(context, 'لا توجد صور. الصور لا تغادر هاتفك.', 'No photos. Photos never leave your phone.'))
                  : Row(children: [
                      for (final p in [photos.last, if (photos.length > 1) photos.first])
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: Column(children: [
                              GestureDetector(
                                onLongPress: () async {
                                  if (!await confirm(context, t(context, 'حذف الصورة نهائياً؟', 'Delete this photo permanently?'))) return;
                                  try {
                                    File(p['path'] as String).deleteSync();
                                  } catch (_) {}
                                  await s.db.deletePhoto(p['id'] as int);
                                  setState(() {});
                                },
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(12),
                                  child: Image.file(File(p['path'] as String), height: 220, fit: BoxFit.cover,
                                      errorBuilder: (_, __, ___) => const SizedBox(height: 220, child: Icon(Icons.broken_image))),
                                ),
                              ),
                              Text((p['ts'] as String).substring(0, 10)),
                            ]),
                          ),
                        ),
                    ]),
            ),
            Text(t(context, '  اضغط مطولاً على صورة لحذفها.', '  Long-press a photo to delete it.'), style: Theme.of(context).textTheme.bodySmall),
          ]);
        },
      ),
    );
  }
}
