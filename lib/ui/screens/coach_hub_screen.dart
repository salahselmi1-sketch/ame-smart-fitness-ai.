// Smart coach: transparent recommendations from the rule-based inference
// engine (reason, data used, missing data, confidence). Plan changes are only
// applied when the user confirms, and each change is logged with its rule.
import 'package:flutter/material.dart';
import '../../core/app_state.dart';
import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../../engines/calc_engine.dart';
import '../../engines/inference_engine.dart';
import '../../engines/plan_engine.dart';
import '../../services/io_service.dart';
import '../widgets/charts.dart';
import '../widgets/common.dart';
import 'plan_screen.dart';

const metricLabels = {
  'pain_max_7d': ['أعلى ألم خلال 7 أيام', 'Max pain (7 d)'],
  'pain_exercise': ['التمرين المرتبط بالألم', 'Exercise linked to pain'],
  'fatigue_avg_3d': ['متوسط التعب (3 أيام)', 'Avg fatigue (3 d)'],
  'soreness_avg_3d': ['متوسط الإجهاد العضلي', 'Avg soreness (3 d)'],
  'readiness': ['الجاهزية', 'Readiness'],
  'avg_sleep_h_7d': ['متوسط النوم (ساعات)', 'Avg sleep (h)'],
  'weight_change_pct_21d': ['تغير الوزن % (21 يوماً)', 'Weight change % (21 d)'],
  'weight_rate_pct_week': ['معدل تغير الوزن %/أسبوع', 'Weight rate %/week'],
  'weight_entries_21d': ['عدد قياسات الوزن', 'Weight entries'],
  'adherence_pct_14d': ['الالتزام % (14 يوماً)', 'Adherence % (14 d)'],
  'avg_kcal_vs_target_pct_14d': ['السعرات مقابل الهدف %', 'Calories vs target %'],
  'avg_protein_vs_target_pct_14d': ['البروتين مقابل الهدف %', 'Protein vs target %'],
  'meal_log_days_14d': ['أيام تسجيل الوجبات', 'Meal-logging days'],
  'avg_steps_7d': ['متوسط الخطوات', 'Avg steps'],
  'e1rm_trend_pct_week': ['اتجاه القوة %/أسبوع', 'Strength trend %/week'],
  'top_set_success': ['إكمال المجموعات العليا', 'Top-set success'],
  'max_fault_repeats_14d': ['تكرار الخطأ الحركي', 'Fault repeats'],
  'fault_exercise': ['تمرين الخطأ', 'Fault exercise'],
  'fault_code': ['نوع الخطأ', 'Fault type'],
  'missing_equipment_count': ['معدات ناقصة', 'Missing equipment'],
  'push_pull_ratio': ['نسبة الدفع/السحب', 'Push/pull ratio'],
  'goal': ['الهدف', 'Goal'],
};

/// Actions the plan engine knows how to apply.
const adaptableActions = {'deload_or_rest', 'regress_exercise', 'stop_exercise_refer', 'reorganize_plan'};

class SmartCoachScreen extends StatefulWidget {
  const SmartCoachScreen({super.key});
  @override
  State<SmartCoachScreen> createState() => _SmartCoachScreenState();
}

class _SmartCoachScreenState extends State<SmartCoachScreen> {
  late Future<(Map<String, dynamic>, List<Recommendation>)> data;

  @override
  void initState() {
    super.initState();
    data = _load();
  }

  Future<(Map<String, dynamic>, List<Recommendation>)> _load() async {
    final s = AppScope.read(context);
    final m = await s.metrics();
    final recs = InferenceEngine(s.rules).run(m);
    await s.db.addRecord(s.uid, 'recommendation_run', {
      'rules': recs.map((r) => r.ruleId).toList(),
      'confidence': recs.map((r) => r.confidence).toList(),
    }, source: 'inference');
    return (m, recs);
  }

  Future<void> _apply(Recommendation r) async {
    final s = AppScope.read(context);
    final plan = await s.db.activePlan(s.uid, 'training');
    if (plan == null) return;
    if (!mounted) return;
    if (!await confirm(context, t(context, 'تطبيق هذا التعديل على خطتك؟ سيتم تسجيل السبب في سجل التعديلات.', 'Apply this change to your plan? The reason will be logged.'))) return;
    final adapted = PlanEngine(s.exercises).adapt(plan, [r.toJson()], s.planInput(e1rm: await s.e1rmMap()));
    await s.db.savePlan(s.uid, 'training', adapted);
    await s.db.audit(s.actor, 'plan_adapted', 'plan', after: r.ruleId);
    if (mounted) toast(context, t(context, 'تم تعديل الخطة', 'Plan updated'));
  }

  Future<void> _explainAi(Recommendation r, Map<String, dynamic> m) async {
    final s = AppScope.read(context);
    final ans = await AiService(s.db).ask(s.aiPolicy, 'explain_recommendation',
        'Explain this recommendation to the user in ${s.locale.languageCode == 'ar' ? 'Arabic' : 'English'}.', {'recommendation': r.toJson(), 'metrics': m});
    if (!mounted) return;
    await showDialog(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(t(d, 'شرح المساعد الذكي', 'AI explanation')),
        content: Text(ans ??
            t(d, 'المساعد الذكي غير مفعّل أو غير متصل. التوصية أعلاه مبنية على قواعد محلية ولا تحتاج إنترنت.',
                'The AI assistant is disabled or offline. The recommendation above comes from local rules and needs no internet.')),
        actions: [FilledButton(onPressed: () => Navigator.pop(d), child: const Text('OK'))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(t(context, 'المدرب الذكي', 'Smart coach')), actions: [
        IconButton(icon: const Icon(Icons.refresh), onPressed: () => setState(() => data = _load())),
      ]),
      body: FutureBuilder<(Map<String, dynamic>, List<Recommendation>)>(
        future: data,
        builder: (c, snap) {
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final (m, recs) = snap.data!;
          return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
            const Disclaimer(
                ar: 'التوصيات صادرة عن محرك قواعد علمية قابل للتعديل من مالك النظام، مع ذكر البيانات المستخدمة ودرجة الثقة. لا يتم تغيير الخطة دون موافقتك.',
                en: 'Recommendations come from an owner-editable rule engine, showing the data used and a confidence level. Your plan never changes without your confirmation.'),
            if (recs.isEmpty) emptyState(context, 'لا توجد توصيات حالياً — استمر في تسجيل بياناتك.', 'No recommendations right now — keep logging your data.', icon: Icons.check_circle_outline),
            for (final r in recs)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Icon(r.priority >= 90 ? Icons.warning : Icons.lightbulb, color: r.priority >= 90 ? AmeColors.red : AmeColors.amber),
                      const SizedBox(width: 8),
                      Expanded(child: Text(t(context, r.textAr, r.textEn), style: Theme.of(context).textTheme.titleSmall)),
                    ]),
                    const SizedBox(height: 8),
                    LinearProgressIndicator(value: r.confidence, color: AmeColors.green),
                    Text('${t(context, 'درجة الثقة', 'Confidence')}: ${(r.confidence * 100).round()}% • ${t(context, 'القاعدة', 'Rule')}: ${r.ruleId} • ${t(context, 'الإجراء', 'Action')}: ${r.action}',
                        style: Theme.of(context).textTheme.bodySmall),
                    const SizedBox(height: 6),
                    Text(t(context, 'البيانات التي استندت إليها:', 'Data used:'), style: Theme.of(context).textTheme.labelLarge),
                    for (final e in r.evidence.entries) Text('• ${opt(context, metricLabels, e.key)}: ${e.value}'),
                    if (r.missing.isNotEmpty)
                      Text('${t(context, 'بيانات غير متوفرة (تخفض الثقة)', 'Missing data (lowers confidence)')}: ${r.missing.map((k) => opt(context, metricLabels, k)).join('، ')}',
                          style: const TextStyle(color: AmeColors.amber)),
                    Wrap(spacing: 8, children: [
                      if (adaptableActions.contains(r.action))
                        FilledButton.tonal(onPressed: () => _apply(r), child: Text(t(context, 'تطبيق على الخطة', 'Apply to plan'))),
                      if (s.modules['ai_assistant'] == true)
                        TextButton.icon(onPressed: () => _explainAi(r, m), icon: const Icon(Icons.auto_awesome), label: Text(t(context, 'شرح بالذكاء الاصطناعي', 'AI explanation'))),
                    ]),
                  ]),
                ),
              ),
            ExpansionTile(
              title: Text(t(context, 'كل المؤشرات المحسوبة', 'All computed metrics')),
              children: [for (final e in m.entries) ListTile(dense: true, title: Text(opt(context, metricLabels, e.key)), trailing: Text('${e.value}'))],
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: OutlinedButton.icon(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PlanScreen())),
                icon: const Icon(Icons.today),
                label: Text(t(context, 'عرض الخطة', 'View plan')),
              ),
            ),
          ]);
        },
      ),
    );
  }
}

/// Focus pages for "weight loss" and "build muscle" from the home grid.
class GoalFocusScreen extends StatelessWidget {
  final String focus; // 'loss' | 'muscle'
  const GoalFocusScreen({super.key, required this.focus});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final loss = focus == 'loss';
    return Scaffold(
      appBar: AppBar(title: Text(loss ? t(context, 'تخفيف الوزن', 'Weight loss') : t(context, 'بناء العضلات', 'Build muscle'))),
      body: FutureBuilder(
        future: Future.wait([
          s.targets(),
          s.db.records(s.uid, 'weight', since: DateTime.now().subtract(const Duration(days: 120))),
          s.e1rmMap(),
          s.db.records(s.uid, 'workout_set', since: DateTime.now().subtract(const Duration(days: 7))),
        ]),
        builder: (c, snap) {
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final tg = snap.data![0] as Map<String, dynamic>?;
          final w = (snap.data![1] as List<Map<String, dynamic>>).reversed.toList();
          final e1 = snap.data![2] as Map<String, double>;
          final sets = snap.data![3] as List<Map<String, dynamic>>;
          final target = (s.profile?['target_weight_kg'] as num?)?.toDouble();
          final start = w.isEmpty ? null : (w.first['kg'] as num).toDouble();
          final cur = w.isEmpty ? null : (w.last['kg'] as num).toDouble();
          final prog = (start != null && cur != null && target != null && start != target)
              ? CalcEngine.goalProgressPct(start, cur, target)
              : null;
          // Weekly sets per muscle (primary muscles of logged exercises).
          final vol = <String, int>{};
          for (final st in sets) {
            final ex = s.exercise(st['exercise_id'] as String);
            for (final m in ((ex?['primary'] as List?) ?? const [])) {
              vol['$m'] = (vol['$m'] ?? 0) + 1;
            }
          }
          String mName(String id) {
            final m = s.muscles.where((x) => x['id'] == id);
            return m.isEmpty ? id : (isAr(context) ? m.first['name_ar'] : m.first['name_en']) as String;
          }

          return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: StatGrid(children: [
                StatTile(label: t(context, 'السعرات المستهدفة', 'Target kcal'), value: fmt(tg?['kcal']), sub: 'TDEE ${fmt(tg?['tdee'])}'),
                StatTile(label: t(context, 'البروتين', 'Protein'), value: '${fmt(tg?['protein'])} g'),
                if (loss) StatTile(label: t(context, 'الوزن الحالي', 'Current'), value: '${fmt(cur, 1)} kg', sub: '${t(context, 'الهدف', 'target')} ${fmt(target, 1)}'),
                if (loss) StatTile(label: t(context, 'التقدم نحو الهدف', 'Progress to goal'), value: prog == null ? '—' : '${prog.round()}%', color: AmeColors.amber),
                if (!loss) StatTile(label: t(context, 'مجموعات هذا الأسبوع', 'Sets this week'), value: '${sets.length}'),
                if (!loss) StatTile(label: t(context, 'تمارين لها 1RM تقديري', 'Exercises with e1RM'), value: '${e1.length}', color: AmeColors.amber),
              ]),
            ),
            if (loss)
              SectionCard(
                title: t(context, 'منحنى الوزن', 'Weight trend'),
                icon: Icons.show_chart,
                child: TrendChart([for (final x in w) (x['ts'] as DateTime, (x['kg'] as num).toDouble())], unit: ' kg'),
              ),
            if (loss)
              Disclaimer(
                  ar: 'العجز الحراري المقترح ${(tg == null ? 0 : ((tg['tdee'] as num) - (tg['kcal'] as num))).round()} سعرة يومياً، ولا ينخفض الهدف عن حد أدنى آمن. المعدل المناسب عادة 0.5–1% من وزن الجسم أسبوعياً.',
                  en: 'Suggested deficit ${(tg == null ? 0 : ((tg['tdee'] as num) - (tg['kcal'] as num))).round()} kcal/day, never below a safe floor. A typical suitable rate is 0.5–1% of body weight per week.'),
            if (!loss)
              SectionCard(
                title: t(context, 'الحجم التدريبي الأسبوعي لكل عضلة (مجموعات)', 'Weekly sets per muscle'),
                icon: Icons.bar_chart,
                child: SimpleBars([for (final e in vol.entries) (mName(e.key), e.value.toDouble())]),
              ),
            if (!loss)
              SectionCard(
                title: t(context, 'الحد الأقصى التقديري لتكرار واحد (e1RM)', 'Estimated 1RM'),
                icon: Icons.fitness_center,
                child: Column(children: [
                  for (final e in e1.entries) ListTile(dense: true, title: Text(s.exName(context, e.key)), trailing: Text('${e.value.toStringAsFixed(1)} kg')),
                  if (e1.isEmpty) Text(t(context, 'سجّل مجموعات بأحمال لحساب 1RM تقديري دون اختبار أقصى حمل.', 'Log loaded sets to estimate 1RM without a max test.')),
                ]),
              ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: FilledButton(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PlanScreen())),
                child: Text(t(context, 'خطة التدريب', 'Training plan')),
              ),
            ),
          ]);
        },
      ),
    );
  }
}
