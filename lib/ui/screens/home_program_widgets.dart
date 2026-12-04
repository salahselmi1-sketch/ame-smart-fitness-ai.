// Clinic-to-home program UI, shared by the specialist (edit + weekly report)
// and the patient (perform today's exercises, camera-verified when possible,
// and send the weekly report to the specialist).
import 'package:flutter/material.dart';
import '../../core/app_state.dart';
import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../../engines/home_program_engine.dart';
import '../../engines/reporting_engine.dart';
import '../../engines/safety_engine.dart';
import '../../services/io_service.dart';
import '../widgets/common.dart';
import 'camera_coach_screen.dart';

const hepFlagLabels = {
  'pain_high': ['ألم ≥ 7/10 — يُنصح بمراجعة المريض قبل الاستمرار', 'Pain ≥ 7/10 — review the patient before continuing'],
  'low_adherence': ['التزام أقل من 50%', 'Adherence below 50 %'],
  'quality_drop': ['انخفاض جودة الأداء (كاميرا)', 'Movement quality dropped (camera)'],
  'rom_decline': ['تراجع المدى الحركي (كاميرا)', 'Range of motion declined (camera)'],
  'no_data': ['لا توجد سجلات في هذه الفترة', 'No logs in this period'],
};

String _day(DateTime d) => d.toIso8601String().substring(0, 10);

class HomeProgramSection extends StatefulWidget {
  final Map<String, dynamic> row; // rehab_cases row
  final Map<String, dynamic> data; // case data
  final bool editable; // specialist
  final Future<void> Function(Map<String, dynamic>) onChanged;
  const HomeProgramSection({super.key, required this.row, required this.data, required this.editable, required this.onChanged});
  @override
  State<HomeProgramSection> createState() => _HomeProgramSectionState();
}

class _HomeProgramSectionState extends State<HomeProgramSection> {
  int get patientId => widget.row['patient_id'] as int;
  String get caseKey => '${widget.row['id']}';
  List<Map<String, dynamic>> get items =>
      ((widget.data['home_exercises'] as List?) ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();

  /// Reports for the last 7 days and the 7 days before, plus today's logs.
  Future<Map<String, dynamic>> _load() async {
    final s = AppScope.read(context);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final since = today.subtract(const Duration(days: 13));
    final logs = (await s.db.records(patientId, 'hep_log', since: since))
        .where((l) => l['case'] == caseKey)
        .map((l) => {...l, 'date': l['date'] ?? _day(l['ts'] as DateTime)})
        .toList();
    final pains = (await s.db.records(patientId, 'pain', since: since))
        .map((p) => {'date': _day(p['ts'] as DateTime), 'intensity': p['intensity'], 'exercise_id': p['exercise_id']})
        .toList();
    final start = DateTime.tryParse(widget.data['hep_start'] as String? ?? '') ?? since;
    final daysSinceStart = today.difference(DateTime(start.year, start.month, start.day)).inDays + 1;
    final cut = _day(today.subtract(const Duration(days: 6)));
    bool cur(Map m) => (m['date'] as String).compareTo(cut) >= 0;
    final dpw = (widget.data['hep_days_per_week'] as num?)?.toInt() ?? 5;
    return {
      'current': HomeProgramEngine.weeklyReport(
          items: items, logs: logs.where(cur).toList(), pains: pains.where(cur).toList(),
          daysObserved: daysSinceStart.clamp(0, 7), defaultDaysPerWeek: dpw),
      'previous': HomeProgramEngine.weeklyReport(
          items: items, logs: logs.where((l) => !cur(l)).toList(), pains: pains.where((p) => !cur(p)).toList(),
          daysObserved: (daysSinceStart - 7).clamp(0, 7), defaultDaysPerWeek: dpw),
      'today': logs.where((l) => l['date'] == _day(today)).toList(),
    };
  }

  Future<void> _editItem(int i) async {
    final it = items[i];
    final sets = TextEditingController(text: '${it['sets'] ?? 2}');
    final reps = TextEditingController(text: '${it['reps'] ?? '10'}');
    final days = TextEditingController(text: '${it['days_per_week'] ?? widget.data['hep_days_per_week'] ?? 5}');
    final notes = TextEditingController(text: it['notes_ar'] as String? ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(AppScope.read(context).exName(d, it['id'] as String)),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            NumField(t(d, 'المجموعات', 'Sets'), sets, decimal: false),
            TextField(controller: reps, decoration: InputDecoration(labelText: t(d, 'الجرعة (مثل 10-12 أو 20-30 s أو 3-5 min)', 'Dose (e.g. 10-12, 20-30 s, 3-5 min)'))),
            NumField(t(d, 'أيام في الأسبوع', 'Days per week'), days, decimal: false),
            TextField(controller: notes, decoration: InputDecoration(labelText: t(d, 'تعليمات للمريض', 'Instructions'))),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(t(d, 'إلغاء', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(t(d, 'حفظ', 'Save'))),
        ],
      ),
    );
    if (ok != true) return;
    final dose = HomeProgramEngine.parseDose(reps.text);
    if (dose == null && mounted) {
      toast(context, t(context, 'تنبيه: الجرعة غير قابلة للقياس آلياً؛ سيُحتسب الإنجاز بعدد المجموعات.', 'Note: dose not machine-readable; completion will count sets only.'));
    }
    final l = items;
    l[i] = {
      ...it,
      'sets': (int.tryParse(sets.text) ?? 2).clamp(1, 10),
      'reps': reps.text.trim(),
      'days_per_week': (int.tryParse(days.text) ?? 5).clamp(1, 7),
      'notes_ar': notes.text.trim(),
    };
    await widget.onChanged({...widget.data, 'home_exercises': l, 'hep_start': widget.data['hep_start'] ?? _day(DateTime.now())});
    setState(() {});
  }

  Future<void> _askPain(String exerciseId) async {
    var pain = 0.0;
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => AlertDialog(
          title: Text(t(d, 'هل شعرت بألم أثناء التمرين؟', 'Any pain during the exercise?')),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('${pain.round()}/10'),
            Slider(value: pain, max: 10, divisions: 10, onChanged: (v) => set(() => pain = v)),
          ]),
          actions: [FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(t(d, 'حفظ', 'Save')))],
        ),
      ),
    );
    if (ok != true || pain < 1 || !mounted) return;
    final s = AppScope.read(context);
    final dec = SafetyEngine.evaluatePain(pain.round());
    await s.db.addRecord(patientId, 'pain', {'intensity': pain.round(), 'exercise_id': exerciseId, 'region': 'other', 'type': 'dull', 'decision': dec.level.name, 'hep': true});
    await s.refreshPainExclusions();
    if (dec.level != SafetyLevel.ok && mounted) {
      await showDialog(
        context: context,
        builder: (d) => AlertDialog(
          icon: Icon(Icons.warning, color: dec.level == SafetyLevel.stop ? AmeColors.red : AmeColors.amber),
          content: Text(dec.level == SafetyLevel.stop
              ? t(d, 'أوقف هذا التمرين وتواصل مع معالجك قبل الجلسة القادمة.', 'Stop this exercise and contact your therapist before the next session.')
              : t(d, dec.messageAr, dec.messageEn)),
          actions: [FilledButton(onPressed: () => Navigator.pop(d), child: const Text('OK'))],
        ),
      );
    }
  }

  Future<void> _doCamera(Map<String, dynamic> it) async {
    final s = AppScope.read(context);
    final ex = s.exercise(it['id'] as String);
    final dose = HomeProgramEngine.parseDose(it['reps']?.toString());
    final res = await Navigator.of(context).push<Map<String, dynamic>>(MaterialPageRoute(
        builder: (_) => CameraCoachScreen(
              ruleId: ex!['camera_rule'] as String,
              exerciseId: it['id'] as String,
              sets: (it['sets'] as num?)?.toInt() ?? 1,
              targetReps: dose?.type == 'reps' ? dose!.max.round() : null,
              restS: 45,
              saveAsWorkout: false,
            )));
    if (res == null || ((res['sets'] as List?) ?? const []).isEmpty) return;
    await s.db.addRecord(patientId, 'hep_log', HomeProgramEngine.logFromCamera(caseKey, it['id'] as String, res, DateTime.now()), source: 'camera');
    await _askPain(it['id'] as String);
    if (mounted) setState(() {});
  }

  Future<void> _doManual(Map<String, dynamic> it) async {
    final s = AppScope.read(context);
    final dose = HomeProgramEngine.parseDose(it['reps']?.toString());
    final setsC = TextEditingController(text: '${it['sets'] ?? 1}');
    final valC = TextEditingController();
    final label = switch (dose?.type) {
      'hold' => t(context, 'مجموع ثواني الثبات', 'Total hold seconds'),
      'time' => t(context, 'الدقائق', 'Minutes'),
      'reps' => t(context, 'مجموع التكرارات', 'Total reps'),
      _ => null,
    };
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(s.exName(d, it['id'] as String)),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          NumField(t(d, 'المجموعات المنفذة', 'Sets done'), setsC, decimal: false),
          if (label != null) NumField(label, valC),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(t(d, 'إلغاء', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(t(d, 'حفظ', 'Save'))),
        ],
      ),
    );
    if (ok != true) return;
    final v = numOf(valC);
    await s.db.addRecord(patientId, 'hep_log', {
      'case': caseKey,
      'date': _day(DateTime.now()),
      'exercise_id': it['id'],
      'sets_done': int.tryParse(setsC.text) ?? 0,
      if (dose?.type == 'reps') 'reps': v ?? 0,
      if (dose?.type == 'hold') 'hold_s': v ?? 0,
      if (dose?.type == 'time') 'minutes': v ?? 0,
      'source': 'manual',
    });
    await _askPain(it['id'] as String);
    if (mounted) setState(() {});
  }

  Future<void> _sharePdf(Map<String, dynamic> rep) async {
    final s = AppScope.read(context);
    final ar = s.locale.languageCode == 'ar';
    String name(String id) => s.exercise(id) == null ? id : (ar ? s.exercise(id)!['name_ar'] : s.exercise(id)!['name_en']) as String;
    final bytes = await ReportingEngine.pdf(
      title: ar ? 'تقرير البرنامج المنزلي — ${widget.data['patient_name']}' : 'Home program report — ${widget.data['patient_name']}',
      paragraphs: [
        '${ar ? 'الفترة' : 'Period'}: ${ar ? 'آخر' : 'last'} ${rep['days_observed']} ${ar ? 'أيام' : 'days'} • ${_day(DateTime.now())}',
        '${ar ? 'الالتزام' : 'Adherence'}: ${rep['adherence_pct'] ?? '-'}% (${rep['sessions_done']}/${rep['sessions_prescribed']})',
        '${ar ? 'الألم (أول/آخر/أقصى)' : 'Pain (first/last/max)'}: ${rep['pain_first'] ?? '-'} / ${rep['pain_last'] ?? '-'} / ${rep['pain_max'] ?? '-'}',
        if ((rep['flags'] as List).isNotEmpty)
          '${ar ? 'تنبيهات' : 'Flags'}: ${(rep['flags'] as List).map((f) => ar ? hepFlagLabels[f]![0] : hepFlagLabels[f]![1]).join(' • ')}',
      ],
      tables: [
        ReportTable(ar ? 'التمارين' : 'Exercises', [
          ar ? 'التمرين' : 'exercise', ar ? 'منفذ/موصوف' : 'done/prescribed', ar ? 'جزئي' : 'partial', ar ? 'الجودة' : 'quality',
          ar ? 'المدى أول→آخر' : 'ROM first→last', ar ? 'موثق بالكاميرا %' : 'camera %'
        ], [
          for (final e in (rep['exercises'] as List))
            [
              name(e['exercise_id'] as String),
              '${e['done_sessions']}/${e['prescribed_sessions']}',
              e['partial_sessions'],
              e['avg_quality'] ?? '-',
              e['rom_first'] == null ? '-' : '${e['rom_first']}° → ${e['rom_last']}°',
              e['camera_verified_pct'] ?? '-',
            ]
        ]),
      ],
      fontData: await IoService.arabicFont(),
      rtl: ar,
      disclaimer: ar
          ? 'تقرير متابعة مولّد من التطبيق. التمارين الموثقة بالكاميرا قيمها تقديرية، وغير الموثقة مُبلّغ عنها ذاتياً.'
          : 'Generated follow-up report. Camera values are estimates; non-camera entries are self-reported.',
    );
    final f = await IoService.saveBytes('home_program_${widget.row['id']}_${_day(DateTime.now())}.pdf', bytes);
    await s.db.audit(s.actor, 'hep_report_shared', 'rehab_cases/${widget.row['id']}');
    await IoService.share(f, text: ar ? 'تقرير البرنامج المنزلي' : 'Home program report');
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final isPatient = s.uid == patientId;
    final ed = widget.editable;
    if (items.isEmpty) {
      return SectionCard(
        title: t(context, 'البرنامج المنزلي', 'Home program'),
        icon: Icons.home,
        child: Text(ed
            ? t(context, 'أسند بروتوكولاً أو أضف تمارين من زر «من بروتوكول».', 'Assign a protocol via “From protocol”.')
            : t(context, 'لم يضع معالجك برنامجاً منزلياً بعد.', 'Your therapist has not set a home program yet.')),
      );
    }
    return FutureBuilder<Map<String, dynamic>>(
      future: _load(),
      builder: (c, snap) {
        if (!snap.hasData) return const Padding(padding: EdgeInsets.all(16), child: LinearProgressIndicator());
        final cur = snap.data!['current'] as Map<String, dynamic>;
        final prev = snap.data!['previous'] as Map<String, dynamic>;
        final todayLogs = (snap.data!['today'] as List).cast<Map<String, dynamic>>();
        final byEx = {for (final e in (cur['exercises'] as List)) e['exercise_id']: e};
        return Column(children: [
          SectionCard(
            title: t(context, 'البرنامج المنزلي', 'Home program'),
            icon: Icons.home,
            child: Column(children: [
              for (final (i, it) in items.indexed)
                () {
                  final ex = s.exercise(it['id'] as String);
                  final done = todayLogs.where((l) => l['exercise_id'] == it['id']).any((l) => HomeProgramEngine.completion(it, l) >= 0.8);
                  final e = byEx[it['id']];
                  return ListTile(
                    dense: true,
                    leading: Icon(done ? Icons.check_circle : Icons.radio_button_unchecked, color: done ? AmeColors.green : null),
                    title: Text(s.exName(context, it['id'] as String)),
                    subtitle: Text('${it['sets']} × ${it['reps']} • ${it['days_per_week'] ?? widget.data['hep_days_per_week'] ?? 5} ${t(context, 'أيام/أسبوع', 'days/wk')}'
                        '${e == null ? '' : ' • ${e['done_sessions']}/${e['prescribed_sessions']}'}'
                        '${(it['notes_ar'] as String? ?? '').isEmpty ? '' : '\n${it['notes_ar']}'}'),
                    trailing: ed
                        ? IconButton(icon: const Icon(Icons.edit), onPressed: () => _editItem(i))
                        : isPatient
                            ? Row(mainAxisSize: MainAxisSize.min, children: [
                                if (ex?['camera_rule'] != null && s.modules['camera_coach'] == true)
                                  IconButton(tooltip: t(context, 'بالكاميرا', 'With camera'), icon: const Icon(Icons.videocam, color: AmeColors.green), onPressed: () => _doCamera(it)),
                                IconButton(tooltip: t(context, 'تسجيل يدوي', 'Log manually'), icon: const Icon(Icons.edit_note), onPressed: () => _doManual(it)),
                              ])
                            : null,
                  );
                }(),
            ]),
          ),
          SectionCard(
            title: t(context, 'المتابعة المنزلية (آخر 7 أيام)', 'Home follow-up (last 7 days)'),
            icon: Icons.insights,
            trailing: IconButton(tooltip: t(context, 'تقرير PDF', 'PDF report'), icon: const Icon(Icons.picture_as_pdf), onPressed: () => _sharePdf(cur)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              StatGrid(children: [
                StatTile(
                    label: t(context, 'الالتزام', 'Adherence'),
                    value: cur['adherence_pct'] == null ? '—' : '${cur['adherence_pct']}%',
                    sub: '${t(context, 'الأسبوع السابق', 'previous')} ${prev['adherence_pct'] ?? '—'}%'),
                StatTile(label: t(context, 'الجلسات', 'Sessions'), value: '${cur['sessions_done']}/${cur['sessions_prescribed']}'),
                StatTile(label: t(context, 'الألم أول→آخر', 'Pain first→last'), value: '${cur['pain_first'] ?? '—'} → ${cur['pain_last'] ?? '—'}', color: AmeColors.amber),
                StatTile(label: t(context, 'أقصى ألم', 'Max pain'), value: '${cur['pain_max'] ?? '—'}', color: (cur['pain_max'] as int? ?? 0) >= 7 ? AmeColors.red : null),
              ]),
              for (final f in (cur['flags'] as List))
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(children: [
                    Icon(Icons.flag, size: 18, color: f == 'pain_high' ? AmeColors.red : AmeColors.amber),
                    const SizedBox(width: 6),
                    Expanded(child: Text(opt(context, hepFlagLabels, f as String))),
                  ]),
                ),
              for (final e in (cur['exercises'] as List))
                if (e['avg_quality'] != null || e['rom_first'] != null)
                  Text('• ${s.exName(context, e['exercise_id'] as String)}: '
                      '${t(context, 'جودة', 'quality')} ${e['avg_quality'] ?? '—'}'
                      '${e['rom_first'] == null ? '' : ' • ${t(context, 'المدى', 'ROM')} ${e['rom_first']}°→${e['rom_last']}°'}'
                      ' • ${t(context, 'موثق بالكاميرا', 'camera-verified')} ${e['camera_verified_pct'] ?? 0}%'),
              const SizedBox(height: 6),
              if (isPatient)
                FilledButton.icon(
                  onPressed: () => _sharePdf(cur),
                  icon: const Icon(Icons.send),
                  label: Text(t(context, 'إرسال التقرير لمعالجي', 'Send report to my therapist')),
                ),
              Text(
                  t(context, 'المعالج هو من يقرر أي تعديل على البرنامج؛ التطبيق لا يغيّره تلقائياً.',
                      'Only the therapist changes the program; the app never changes it automatically.'),
                  style: Theme.of(context).textTheme.bodySmall),
            ]),
          ),
        ]);
      },
    );
  }
}
