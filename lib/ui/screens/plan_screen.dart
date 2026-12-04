import 'dart:math' as math;
import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/app_state.dart';
import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../../engines/calc_engine.dart';
import '../../engines/plan_engine.dart';
import '../../engines/safety_engine.dart';
import '../../services/voice_service.dart';
import '../widgets/common.dart';
import 'camera_coach_screen.dart';
import 'library_screens.dart';
import 'safety_screen.dart';

const templateLabels = {
  'full_body_a': ['جسم كامل (أ)', 'Full body A'],
  'full_body_b': ['جسم كامل (ب)', 'Full body B'],
  'upper': ['الجزء العلوي', 'Upper body'],
  'lower': ['الجزء السفلي', 'Lower body'],
  'push': ['دفع', 'Push'],
  'pull': ['سحب', 'Pull'],
  'legs': ['أرجل', 'Legs'],
  'functional': ['وظيفي وتوازن', 'Functional & balance'],
  'cardio': ['تحمل قلبي', 'Cardio'],
};

const splitLabels = {
  'full_body': ['الجسم الكامل Full Body', 'Full Body'],
  'upper_lower': ['علوي/سفلي Upper/Lower', 'Upper/Lower'],
  'push_pull_legs': ['دفع/سحب/أرجل PPL', 'Push/Pull/Legs'],
  'functional': ['تدريب وظيفي وتوازن', 'Functional & balance'],
  'cardio_mix': ['تحمل قلبي مع قوة', 'Cardio mix'],
};

class PlanScreen extends StatefulWidget {
  const PlanScreen({super.key});
  @override
  State<PlanScreen> createState() => _PlanScreenState();
}

class _PlanScreenState extends State<PlanScreen> {
  Map<String, dynamic>? plan;
  int todayIndex = 0;
  bool loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final s = AppScope.read(context);
    plan = await s.db.activePlan(s.uid, 'training');
    if (plan != null) {
      // Next day in the rotation = sessions completed since the plan was created.
      final created = DateTime.tryParse(plan!['created'] as String? ?? '') ?? DateTime(2000);
      final sessions = await s.db.records(s.uid, 'session', since: created);
      final n = (plan!['days'] as List).length;
      todayIndex = n == 0 ? 0 : sessions.length % n;
    }
    if (mounted) setState(() => loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final allowed = s.screeningLevel != SafetyLevel.needsClearance;
    return Scaffold(
      appBar: AppBar(title: Text(t(context, 'الخطة التدريبية', 'Training plan')), actions: [
        IconButton(
          tooltip: t(context, 'إعادة إنشاء الخطة', 'Regenerate plan'),
          icon: const Icon(Icons.autorenew),
          onPressed: !allowed
              ? null
              : () async {
                  if (!await confirm(context, t(context, 'إنشاء خطة جديدة حسب بياناتك الحالية؟', 'Generate a new plan from your current data?'))) return;
                  await s.generatePlan();
                  await _load();
                },
        ),
      ]),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : !allowed
              ? const Disclaimer(
                  ar: 'التدريب موقوف حتى الحصول على موافقة الطبيب بناءً على التقييم الأولي. بعد الموافقة حدّث التقييم من الإعدادات ← تعديل الملف.',
                  en: 'Training is blocked until medical clearance (initial screening). After clearance, update the screening in Settings → Edit profile.')
              : plan == null
                  ? Center(
                      child: FilledButton(
                          onPressed: () async {
                            await s.generatePlan();
                            await _load();
                          },
                          child: Text(t(context, 'إنشاء خطة', 'Create plan'))))
                  : _body(context, s),
    );
  }

  Widget _body(BuildContext context, AppState s) {
    final p = plan!;
    final days = (p['days'] as List).cast<Map<String, dynamic>>();
    final changes = (p['changes'] as List? ?? const []).cast<Map>();
    return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
      Padding(
        padding: const EdgeInsets.all(12),
        child: StatGrid(children: [
          StatTile(label: t(context, 'النظام', 'Split'), value: opt(context, splitLabels, p['split'] as String)),
          StatTile(label: t(context, 'أيام/أسبوع', 'Days/week'), value: '${p['days_per_week']}', sub: '${t(context, 'راحة', 'Rest')}: ${p['rest_days']}'),
          StatTile(label: t(context, 'إعادة التقييم', 'Reassess'), value: '${p['reassess_after_weeks']} ${t(context, 'أسابيع', 'weeks')}', color: AmeColors.amber),
          StatTile(label: t(context, 'التدرج', 'Progression'), value: t(context, 'تدرج مزدوج', 'Double progression')),
        ]),
      ),
      if ((p['missing_equipment_count'] as int? ?? 0) > 0)
        Disclaimer(
            ar: 'بعض التمارين تحتاج معدات غير متوفرة لديك؛ تم اقتراح بدائل مناسبة (${p['missing_equipment_count']}).',
            en: 'Some exercises need equipment you lack; alternatives were suggested (${p['missing_equipment_count']}).'),
      for (var i = 0; i < days.length; i++) _dayCard(context, s, days[i], i == todayIndex),
      if (changes.isNotEmpty)
        SectionCard(
          title: t(context, 'سجل تعديلات الخطة', 'Plan change log'),
          icon: Icons.history_edu,
          child: Column(children: [
            for (final c in changes)
              ListTile(dense: true, leading: const Icon(Icons.rule), title: Text('${c['change']}'), subtitle: Text('${t(context, 'القاعدة', 'Rule')}: ${c['rule']} ${c['from'] != null ? '• ${c['from']} → ${c['to']}' : ''}')),
          ]),
        ),
    ]);
  }

  Widget _dayCard(BuildContext context, AppState s, Map<String, dynamic> d, bool today) {
    final main = (d['main'] as List).cast<Map<String, dynamic>>();
    return Card(
      shape: today ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: AmeColors.green, width: 2)) : null,
      child: ExpansionTile(
        initiallyExpanded: today,
        title: Text('${t(context, 'اليوم', 'Day')} ${(d['index'] as int) + 1}: ${opt(context, templateLabels, d['template'] as String)}${today ? ' • ${t(context, 'التالي', 'Next')}' : ''}'),
        subtitle: Text('≈ ${d['est_minutes']} ${t(context, 'دقيقة', 'min')} • ${main.length} ${t(context, 'تمارين', 'exercises')}'),
        children: [
          ListTile(dense: true, leading: const Icon(Icons.local_fire_department, color: AmeColors.amber), title: Text(t(context, 'الإحماء', 'Warm-up')),
              subtitle: Text((d['warmup'] as List).map((w) => s.exName(context, w['exercise_id'] as String)).join(' • '))),
          for (final m in main)
            ListTile(
              title: Text(s.exName(context, m['exercise_id'] as String)),
              subtitle: Text(_rx(context, m)),
              leading: Icon(m['camera'] == true ? Icons.videocam : Icons.fitness_center, color: AmeColors.green),
              trailing: (m['alternatives'] as List).isEmpty
                  ? null
                  : IconButton(
                      tooltip: t(context, 'بديل', 'Alternative'),
                      icon: const Icon(Icons.swap_horiz),
                      onPressed: () => _swap(context, s, d, m),
                    ),
              onTap: () {
                final ex = s.exercise(m['exercise_id'] as String);
                if (ex != null) Navigator.of(context).push(MaterialPageRoute(builder: (_) => ExerciseDetailScreen(ex: ex)));
              },
            ),
          ListTile(dense: true, leading: const Icon(Icons.self_improvement, color: AmeColors.green), title: Text(t(context, 'التهدئة والإطالة', 'Cool-down & stretching')),
              subtitle: Text((d['cooldown'] as List).map((w) => '${s.exName(context, w['exercise_id'] as String)} ${w['seconds']}s').join(' • '))),
          Padding(
            padding: const EdgeInsets.all(12),
            child: FilledButton.icon(
              onPressed: () async {
                await Navigator.of(context).push(MaterialPageRoute(builder: (_) => WorkoutScreen(day: d)));
                await _load();
              },
              icon: const Icon(Icons.play_arrow),
              label: Text(t(context, 'ابدأ هذا اليوم', 'Start this day')),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _swap(BuildContext context, AppState s, Map<String, dynamic> d, Map<String, dynamic> m) async {
    final alts = (m['alternatives'] as List).cast<String>();
    final pick = await showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(
        title: Text(t(c, 'اختر بديلاً', 'Choose an alternative')),
        children: [for (final a in alts) SimpleDialogOption(onPressed: () => Navigator.pop(c, a), child: Text(s.exName(c, a)))],
      ),
    );
    if (pick == null) return;
    final from = m['exercise_id'];
    m['exercise_id'] = pick;
    m['camera'] = s.exercise(pick)?['camera_rule'] != null;
    m['alternatives'] = [from, ...alts.where((x) => x != pick)];
    (plan!['changes'] as List).add({'rule': 'user_swap', 'change': 'replaced', 'from': from, 'to': pick});
    await s.db.savePlan(s.uid, 'training', plan!);
    await s.db.audit(s.actor, 'plan_swap', 'plan', after: '$from->$pick');
    setState(() {});
  }
}

String _rx(BuildContext c, Map<String, dynamic> m) {
  final unit = m['unit'] == 'min' ? t(c, 'دقيقة', 'min') : (m['unit'] == 's' ? t(c, 'ث', 's') : t(c, 'تكرار', 'reps'));
  final reps = m['reps_min'] == m['reps_max'] ? '${m['reps_max']}' : '${m['reps_min']}–${m['reps_max']}';
  final load = m['load_kg'] != null ? ' • ${m['load_kg']} kg' : '';
  return '${m['sets']} × $reps $unit • RIR ${m['rir']} • ${t(c, 'راحة', 'rest')} ${m['rest_s']}s • ${t(c, 'إيقاع', 'tempo')} ${m['tempo'] ?? '-'}$load';
}

/// Guided session: logs each set (reps, load, RIR), runs rest timers with
/// voice cues and records session RPE. Camera exercises open the live coach.
class WorkoutScreen extends StatefulWidget {
  final Map<String, dynamic> day;
  const WorkoutScreen({super.key, required this.day});
  @override
  State<WorkoutScreen> createState() => _WorkoutScreenState();
}

class _WorkoutScreenState extends State<WorkoutScreen> {
  final voice = VoiceService();
  final started = DateTime.now();
  int exIndex = 0;
  final Map<int, List<Map<String, dynamic>>> logged = {};
  int? rest;
  Timer? timer;
  final reps = TextEditingController();
  final load = TextEditingController();
  double rir = 2;
  Map<String, dynamic>? suggestion;

  late final bool ramadan = AppScope.read(context).ramadanActive;
  late final bool fastedStart = AppScope.read(context).isFastingNow();
  // During Ramadan: sets −20 % (min 1); RPE cap 6 while fasting, 8 otherwise.
  late final List<Map<String, dynamic>> main = [
    for (final m in (widget.day['main'] as List).cast<Map<String, dynamic>>())
      ramadan ? {...m, 'sets': ((m['sets'] as int) * 0.8).round().clamp(1, 99), 'rir': math.max(m['rir'] as int, fastedStart ? 4 : 2)} : m
  ];

  @override
  void initState() {
    super.initState();
    final s = AppScope.read(context);
    if (s.modules['voice'] == true) voice.init(s.locale.languageCode);
    _prepare();
  }

  Future<void> _prepare() async {
    if (exIndex >= main.length) return;
    final s = AppScope.read(context);
    final m = main[exIndex];
    reps.text = '${m['reps_max']}';
    load.text = m['load_kg'] == null ? '' : '${m['load_kg']}';
    rir = (m['rir'] as num).toDouble();
    // Progression suggestion from the last session of this exercise.
    final hist = await s.db.records(s.uid, 'workout_set', since: DateTime.now().subtract(const Duration(days: 30)));
    final prev = hist.where((h) => h['exercise_id'] == m['exercise_id']).toList();
    if (prev.isNotEmpty) {
      final lastDay = (prev.first['ts'] as DateTime).toIso8601String().substring(0, 10);
      final last = prev.where((h) => (h['ts'] as DateTime).toIso8601String().substring(0, 10) == lastDay).toList();
      final ex = s.exercise(m['exercise_id'] as String);
      suggestion = PlanEngine.nextPrescription(
        lastSets: last.map((h) => SetEntry((h['reps'] as num).toInt(), (h['load'] as num? ?? 0).toDouble())).toList(),
        lastRir: last.map((h) => (h['rir'] as num?)?.toInt()).whereType<int>().toList(),
        repsMin: m['reps_min'] as int,
        repsMax: m['reps_max'] as int,
        targetRir: m['rir'] as int,
        load: (last.first['load'] as num? ?? 0).toDouble(),
        lowerBody: const {'squat', 'hinge', 'lunge', 'calf'}.contains(ex?['pattern']),
      );
      if ((suggestion!['load'] as num) > 0) load.text = '${suggestion!['load']}';
    } else {
      suggestion = null;
    }
    if (mounted) setState(() {});
    voice.say(voice.start(s.exName(context, m['exercise_id'] as String)), key: 'start', minGap: Duration.zero);
  }

  @override
  void dispose() {
    timer?.cancel();
    voice.stopSpeaking();
    super.dispose();
  }

  Future<void> _logSet() async {
    final s = AppScope.read(context);
    final m = main[exIndex];
    final r = int.tryParse(reps.text.trim());
    if (r == null || r < 0) {
      toast(context, t(context, 'أدخل عدد التكرارات', 'Enter reps'));
      return;
    }
    final l = numOf(load) ?? 0;
    final entry = {
      'exercise_id': m['exercise_id'],
      'reps': r,
      'load': l,
      'rir': rir.round(),
      'rpe': CalcEngine.rpeFromRir(rir.round()),
      'reps_max': m['reps_max'],
      'unit': m['unit'],
    };
    await s.db.addRecord(s.uid, 'workout_set', entry);
    logged.putIfAbsent(exIndex, () => []).add(entry);
    final done = logged[exIndex]!.length;
    voice.say(voice.setDone(done), key: 'set', minGap: Duration.zero);
    if (done >= (m['sets'] as int)) {
      _next();
    } else {
      _startRest(m['rest_s'] as int);
    }
    setState(() {});
  }

  void _startRest(int sec) {
    timer?.cancel();
    rest = sec;
    voice.say(voice.rest(sec), key: 'rest', minGap: Duration.zero);
    timer = Timer.periodic(const Duration(seconds: 1), (tm) {
      if (!mounted) return tm.cancel();
      setState(() {
        rest = rest! - 1;
        if (rest == 10) voice.say(voice.breath(), key: 'breath');
        if (rest! <= 0) {
          rest = null;
          tm.cancel();
          voice.say(voice.lang == 'ar' ? 'ابدأ المجموعة التالية' : 'Start next set', key: 'go', minGap: Duration.zero);
        }
      });
    });
  }

  void _next() {
    timer?.cancel();
    rest = null;
    setState(() => exIndex++);
    _prepare();
  }

  Future<void> _finish() async {
    final s = AppScope.read(context);
    var rpe = 6.0;
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => AlertDialog(
          title: Text(t(d, 'ما مدى صعوبة الجلسة؟ (RPE)', 'How hard was the session? (RPE)')),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('${rpe.round()}/10'),
            Slider(value: rpe, min: 1, max: 10, divisions: 9, onChanged: (v) => set(() => rpe = v)),
          ]),
          actions: [FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(t(d, 'حفظ', 'Save')))],
        ),
      ),
    );
    if (ok != true) return;
    final minutes = DateTime.now().difference(started).inMinutes.clamp(1, 600);
    final kg = await s.latestWeight() ?? 70;
    final mets = main.map((m) => (s.exercise(m['exercise_id'] as String)?['met'] as num?)?.toDouble() ?? 4.0).toList();
    final met = mets.isEmpty ? 4.0 : mets.reduce((a, b) => a + b) / mets.length;
    await s.db.addRecord(s.uid, 'session', {
      'template': widget.day['template'],
      'minutes': minutes,
      'rpe': rpe.round(),
      'session_load': CalcEngine.sessionLoad(rpe.roundToDouble(), minutes.toDouble()),
      if (ramadan) 'ramadan': true,
      if (fastedStart) 'fasted': true,
      'kcal_est': CalcEngine.activityKcal(met, kg, minutes.toDouble()).round(),
      'sets': logged.values.fold<int>(0, (a, l) => a + l.length),
      'volume_load': logged.values.expand((l) => l).fold<double>(0, (a, e) => a + (e['reps'] as int) * (e['load'] as double)),
    });
    await s.db.audit(s.actor, 'session_completed', 'session');
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final doneAll = exIndex >= main.length;
    return Scaffold(
      appBar: AppBar(title: Text(opt(context, templateLabels, widget.day['template'] as String)), actions: [
        IconButton(icon: const Icon(Icons.emergency, color: AmeColors.red), onPressed: () => showSymptomCheck(context)),
      ]),
      body: doneAll
          ? Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.emoji_events, size: 64, color: AmeColors.green),
                Text(t(context, 'انتهت التمارين الرئيسية. لا تنسَ التهدئة والإطالة.', 'Main work done. Do your cool-down & stretches.')),
                const SizedBox(height: 12),
                FilledButton(onPressed: _finish, child: Text(t(context, 'إنهاء الجلسة', 'Finish session'))),
              ]),
            )
          : _exercise(context, s),
    );
  }

  Widget _exercise(BuildContext context, AppState s) {
    final m = main[exIndex];
    final ex = s.exercise(m['exercise_id'] as String);
    final done = logged[exIndex]?.length ?? 0;
    return ListView(padding: const EdgeInsets.all(12), children: [
      LinearProgressIndicator(value: exIndex / main.length),
      if (ramadan)
        Card(
          color: AmeColors.amber.withValues(alpha: 0.15),
          child: ListTile(
            leading: const Icon(Icons.nightlight_round, color: AmeColors.amber),
            title: Text(fastedStart
                ? t(context, 'أنت صائم: شدة خفيفة فقط (RPE ≤ 6)، توقف عند أي دوار.', 'Fasting: easy effort only (RPE ≤ 6); stop if dizzy.')
                : t(context, 'رمضان: المجموعات مخفضة 20%.', 'Ramadan: sets reduced by 20 %.')),
          ),
        ),
      const SizedBox(height: 10),
      Text(s.exName(context, m['exercise_id'] as String), style: Theme.of(context).textTheme.headlineSmall),
      Text(_rx(context, m)),
      if (suggestion != null)
        Card(
          child: ListTile(
            leading: const Icon(Icons.trending_up, color: AmeColors.green),
            title: Text(t(context, 'اقتراح التدرج', 'Progression suggestion')),
            subtitle: Text('${suggestion!['decision']} • ${t(context, 'الحمل', 'load')} ${suggestion!['load']} kg'
                '${suggestion!['reps_target'] != null ? ' • ${t(context, 'التكرارات', 'reps')} ${suggestion!['reps_target']}' : ''}\n'
                '${t(context, 'مبني على آخر جلسة لهذا التمرين (التكرارات وRIR).', 'Based on your last session of this exercise (reps & RIR).')}'),
          ),
        ),
      if (ex != null)
        ExpansionTile(title: Text(t(context, 'طريقة الأداء', 'How to perform')), children: [
          for (final st in ((isAr(context) ? ex['steps_ar'] : ex['steps_en']) as List)) ListTile(dense: true, leading: const Icon(Icons.chevron_right), title: Text('$st')),
        ]),
      const SizedBox(height: 8),
      Text('${t(context, 'المجموعة', 'Set')} ${done + 1}/${m['sets']}', style: Theme.of(context).textTheme.titleMedium),
      if (rest != null)
        Card(
          color: AmeColors.navy2,
          child: ListTile(
            leading: const Icon(Icons.timer, color: AmeColors.green),
            title: Text('${t(context, 'راحة', 'Rest')}: $rest s', style: const TextStyle(color: Colors.white)),
            trailing: TextButton(onPressed: () => setState(() { timer?.cancel(); rest = null; }), child: Text(t(context, 'تخطي', 'Skip'))),
          ),
        ),
      Row(children: [
        Expanded(child: NumField(m['unit'] == 's' ? t(context, 'الثواني', 'Seconds') : (m['unit'] == 'min' ? t(context, 'الدقائق', 'Minutes') : t(context, 'التكرارات', 'Reps')), reps, decimal: false)),
        const SizedBox(width: 8),
        Expanded(child: NumField(t(context, 'الحمل (كغ)', 'Load (kg)'), load, suffix: 'kg')),
      ]),
      Text('RIR (${t(context, 'تكرارات متبقية', 'reps in reserve')}): ${rir.round()} • RPE ≈ ${CalcEngine.rpeFromRir(rir.round()).round()}'),
      Slider(value: rir, min: 0, max: 5, divisions: 5, onChanged: (v) => setState(() => rir = v)),
      Row(children: [
        Expanded(child: FilledButton.icon(onPressed: _logSet, icon: const Icon(Icons.check), label: Text(t(context, 'تسجيل المجموعة', 'Log set')))),
        const SizedBox(width: 8),
        if (m['camera'] == true && s.modules['camera_coach'] == true)
          Expanded(
            child: OutlinedButton.icon(
              icon: const Icon(Icons.videocam),
              label: Text(t(context, 'بالكاميرا', 'With camera')),
              onPressed: () async {
                final res = await Navigator.of(context).push<Map<String, dynamic>>(MaterialPageRoute(
                    builder: (_) => CameraCoachScreen(
                        ruleId: ex!['camera_rule'] as String,
                        exerciseId: m['exercise_id'] as String,
                        sets: (m['sets'] as int) - done,
                        targetReps: m['unit'] == 'reps' ? m['reps_max'] as int : null,
                        restS: m['rest_s'] as int)));
                if (res != null) {
                  final setsDone = (res['sets'] as List).length;
                  logged.putIfAbsent(exIndex, () => []).addAll(List.generate(setsDone, (i) => {
                        'reps': ((res['sets'] as List)[i]['reps'] as int),
                        'load': 0.0,
                      }));
                  if ((logged[exIndex]!.length) >= (m['sets'] as int)) _next();
                  setState(() {});
                }
              },
            ),
          ),
      ]),
      const SizedBox(height: 8),
      Row(children: [
        TextButton.icon(onPressed: _next, icon: const Icon(Icons.skip_next), label: Text(t(context, 'التمرين التالي', 'Next exercise'))),
        const Spacer(),
        TextButton.icon(
          onPressed: () async {
            final d = await logPain(context, exerciseId: m['exercise_id'] as String);
            if (d != null && !d.allowsTraining) _next();
          },
          icon: const Icon(Icons.personal_injury, color: AmeColors.amber),
          label: Text(t(context, 'ألم', 'Pain')),
        ),
      ]),
      for (final e in logged[exIndex] ?? const <Map<String, dynamic>>[])
        ListTile(dense: true, leading: const Icon(Icons.done, color: AmeColors.green), title: Text('${e['reps']} × ${e['load']} kg • RIR ${e['rir'] ?? '-'}')),
    ]);
  }
}
