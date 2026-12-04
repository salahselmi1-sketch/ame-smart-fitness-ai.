// AME Progress Engine — turns raw records into the metrics consumed by the
// Inference Engine and dashboard. Missing data yields null (never invented).
import 'calc_engine.dart';

class WeightEntry {
  final DateTime date;
  final double kg;
  const WeightEntry(this.date, this.kg);
}

class WorkoutSet {
  final DateTime date;
  final String exerciseId;
  final String pattern; // from library (push_h, pull_v, ...)
  final int reps;
  final double load;
  final int? rir;
  final int repsMax; // plan's top of range
  const WorkoutSet(this.date, this.exerciseId, this.pattern, this.reps, this.load,
      this.rir, this.repsMax);
}

class DailyLog {
  final DateTime date;
  final double? sleepH, fatigue, soreness, stress, restingHr;
  const DailyLog(this.date,
      {this.sleepH, this.fatigue, this.soreness, this.stress, this.restingHr});
}

class PainLog {
  final DateTime date;
  final int intensity;
  final String? exerciseId;
  const PainLog(this.date, this.intensity, this.exerciseId);
}

class FaultLog {
  final DateTime date;
  final String exerciseId;
  final String code;
  const FaultLog(this.date, this.exerciseId, this.code);
}

class NutritionDay {
  final DateTime date;
  final double kcal, protein;
  const NutritionDay(this.date, this.kcal, this.protein);
}

double? _avg(Iterable<double> v) =>
    v.isEmpty ? null : ((v.reduce((a, b) => a + b) / v.length) * 10).roundToDouble() / 10;

class ProgressEngine {
  /// Readiness 0..100 (heuristic, documented in docs/FORMULAS.md):
  /// sleep 40% (7–9 h = full), fatigue 25%, soreness 20%, stress 15%;
  /// −10 if resting HR is > 7 bpm above the 14-day baseline.
  static double? readiness(DailyLog? today, {double? rhrBaseline}) {
    if (today == null) return null;
    final parts = <double>[];
    final weights = <double>[];
    if (today.sleepH != null) {
      final s = today.sleepH!;
      final score = s >= 7 && s <= 9 ? 100.0 : (s < 7 ? (s / 7 * 100) : 90.0);
      parts.add(score.clamp(0, 100).toDouble());
      weights.add(0.40);
    }
    void inv(double? v, double w) {
      if (v == null) return;
      parts.add(((10 - v) / 9 * 100).clamp(0, 100).toDouble());
      weights.add(w);
    }

    inv(today.fatigue, 0.25);
    inv(today.soreness, 0.20);
    inv(today.stress, 0.15);
    if (parts.isEmpty) return null;
    double s = 0, wsum = 0;
    for (var i = 0; i < parts.length; i++) {
      s += parts[i] * weights[i];
      wsum += weights[i];
    }
    var r = s / wsum;
    if (today.restingHr != null && rhrBaseline != null && today.restingHr! - rhrBaseline > 7) {
      r -= 10;
    }
    return r.clamp(0, 100).roundToDouble();
  }

  static Map<String, dynamic> buildMetrics({
    required DateTime now,
    required String goal,
    List<WeightEntry> weights = const [],
    List<WorkoutSet> sets = const [],
    int sessionsPlanned14d = 0,
    int sessionsCompleted14d = 0,
    List<DailyLog> daily = const [],
    List<PainLog> pain = const [],
    List<FaultLog> faults = const [],
    List<NutritionDay> nutrition = const [],
    double? kcalTarget,
    double? proteinTarget,
    int? missingEquipment,
    double? avgSteps7d,
    double? rhrBaseline,
  }) {
    bool within(DateTime d, int days) => now.difference(d).inHours <= days * 24 && !d.isAfter(now);
    final m = <String, dynamic>{'goal': goal};

    // Weight
    final w21 = weights.where((w) => within(w.date, 21)).toList()
      ..sort((a, b) => a.date.compareTo(b.date));
    m['weight_entries_21d'] = w21.length;
    if (w21.length >= 2) {
      final first = w21.first.kg, last = w21.last.kg;
      m['weight_change_pct_21d'] = ((last - first) / first * 1000).roundToDouble() / 10;
      final xs = w21.map((w) => w.date.difference(w21.first.date).inHours / (24 * 7)).toList();
      final slope = CalcEngine.linearSlope(xs, w21.map((w) => w.kg).toList());
      if (slope != null) {
        m['weight_rate_pct_week'] = (slope / first * 1000).roundToDouble() / 10;
      }
    }

    // Adherence
    if (sessionsPlanned14d > 0) {
      m['sessions_planned_14d'] = sessionsPlanned14d;
      m['adherence_pct_14d'] = CalcEngine.adherencePct(sessionsCompleted14d, sessionsPlanned14d);
    }

    // Strength trend: best e1RM per exercise per day, averaged trend across exercises
    final byEx = <String, Map<String, double>>{};
    for (final s in sets.where((s) => within(s.date, 42) && s.load > 0)) {
      final e = CalcEngine.estimate1RM(s.load, s.reps, rir: s.rir ?? 0);
      if (e == null) continue;
      final day = DateTime(s.date.year, s.date.month, s.date.day).toIso8601String();
      final mp = byEx.putIfAbsent(s.exerciseId, () => {});
      if ((mp[day] ?? 0) < e) mp[day] = e;
    }
    final trends = <double>[];
    for (final mp in byEx.values) {
      if (mp.length < 3) continue;
      final pts = mp.entries.map((e) => DatedValue(DateTime.parse(e.key), e.value)).toList()
        ..sort((a, b) => a.date.compareTo(b.date));
      final t = CalcEngine.strengthTrendPctPerWeek(pts);
      if (t != null) trends.add(t);
    }
    if (trends.isNotEmpty) m['e1rm_trend_pct_week'] = _avg(trends);

    // Top-set success: last session of each exercise in the last 7 days
    final recent = sets.where((s) => within(s.date, 7)).toList();
    if (recent.isNotEmpty) {
      final lastDay = <String, DateTime>{};
      for (final s in recent) {
        final d = DateTime(s.date.year, s.date.month, s.date.day);
        if (lastDay[s.exerciseId] == null || d.isAfter(lastDay[s.exerciseId]!)) {
          lastDay[s.exerciseId] = d;
        }
      }
      final last = recent.where((s) {
        final d = DateTime(s.date.year, s.date.month, s.date.day);
        return d == lastDay[s.exerciseId];
      });
      m['top_set_success'] = last.every((s) => s.reps >= s.repsMax);
    }

    // Push/pull balance (sets, 14 days)
    var push = 0, pull = 0;
    for (final s in sets.where((s) => within(s.date, 14))) {
      if (s.pattern.startsWith('push') || s.pattern == 'raise') push++;
      if (s.pattern.startsWith('pull')) pull++;
    }
    if (push + pull >= 6 && pull > 0) {
      m['push_pull_ratio'] = (push / pull * 100).roundToDouble() / 100;
    }

    // Recovery
    final d7 = daily.where((d) => within(d.date, 7)).toList();
    final d3 = daily.where((d) => within(d.date, 3)).toList();
    m['avg_sleep_h_7d'] = _avg(d7.map((d) => d.sleepH).whereType<double>());
    m['fatigue_avg_3d'] = _avg(d3.map((d) => d.fatigue).whereType<double>());
    m['soreness_avg_3d'] = _avg(d3.map((d) => d.soreness).whereType<double>());
    final sorted = [...daily]..sort((a, b) => b.date.compareTo(a.date));
    if (sorted.isNotEmpty && within(sorted.first.date, 1)) {
      m['readiness'] = readiness(sorted.first, rhrBaseline: rhrBaseline);
    }

    // Pain
    final p7 = pain.where((p) => within(p.date, 7)).toList()
      ..sort((a, b) => b.intensity.compareTo(a.intensity));
    if (p7.isNotEmpty) {
      m['pain_max_7d'] = p7.first.intensity;
      m['pain_exercise'] = p7.first.exerciseId;
    }

    // Faults
    final f14 = faults.where((f) => within(f.date, 14));
    final counts = <String, int>{};
    for (final f in f14) {
      final k = '${f.exerciseId}|${f.code}';
      counts[k] = (counts[k] ?? 0) + 1;
    }
    if (counts.isNotEmpty) {
      final keys = counts.keys.toList()
        ..sort((a, b) {
          final c = counts[b]!.compareTo(counts[a]!);
          return c != 0 ? c : a.compareTo(b);
        });
      final top = keys.first;
      m['max_fault_repeats_14d'] = counts[top];
      m['fault_exercise'] = top.split('|')[0];
      m['fault_code'] = top.split('|')[1];
    }

    // Nutrition
    final n14 = nutrition.where((n) => within(n.date, 14) && n.kcal > 0).toList();
    m['meal_log_days_14d'] = n14.length;
    if (n14.isNotEmpty && kcalTarget != null && kcalTarget > 0) {
      m['avg_kcal_vs_target_pct_14d'] =
          _avg(n14.map((n) => n.kcal / kcalTarget * 100).map((v) => v.roundToDouble()));
    }
    if (n14.isNotEmpty && proteinTarget != null && proteinTarget > 0) {
      m['avg_protein_vs_target_pct_14d'] =
          _avg(n14.map((n) => n.protein / proteinTarget * 100).map((v) => v.roundToDouble()));
    }
    if (missingEquipment != null) m['missing_equipment_count'] = missingEquipment;
    if (avgSteps7d != null) m['avg_steps_7d'] = avgSteps7d;
    m.removeWhere((k, v) => v == null);
    return m;
  }
}
