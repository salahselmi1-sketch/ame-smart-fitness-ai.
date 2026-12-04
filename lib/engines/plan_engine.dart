// AME Fitness Engine — automatic, rule-based plan generation & adaptation.
// Deterministic: the same inputs always produce the same plan, and every
// change made by adaptation is recorded with its reason.
import 'dart:math' as math;
import 'calc_engine.dart';
import 'safety_engine.dart';

class PlanInput {
  final Goal goal;
  final String level; // beginner | intermediate | advanced
  final int daysPerWeek;
  final int minutesPerSession;
  final Set<String> equipment; // e.g. {'none','chair','dumbbell'}
  final Set<String> restrictions; // contraindication tags of the user
  final bool hiitAllowed;
  final int age;
  final Map<String, double> e1rm; // exerciseId -> estimated 1RM (kg)
  const PlanInput({
    required this.goal,
    required this.level,
    required this.daysPerWeek,
    required this.minutesPerSession,
    required this.equipment,
    this.restrictions = const {},
    this.hiitAllowed = false,
    this.age = 30,
    this.e1rm = const {},
  });
}

class Prescription {
  final int sets, repsMin, repsMax, rir, restS;
  final bool isHold;
  const Prescription(this.sets, this.repsMin, this.repsMax, this.rir, this.restS,
      {this.isHold = false});
}

int levelNum(String l) => l == 'advanced' ? 3 : (l == 'intermediate' ? 2 : 1);

class PlanEngine {
  final List<Map<String, dynamic>> library;
  PlanEngine(this.library);

  static String chooseSplit(PlanInput i) {
    const functional = {
      Goal.rehab,
      Goal.seniorFunction,
      Goal.balance,
      Goal.posture,
      Goal.flexibility,
      Goal.injuryPrevention,
    };
    if (functional.contains(i.goal) || i.age >= 65) return 'functional';
    if (i.goal == Goal.cardioEndurance) return 'cardio_mix';
    if (i.daysPerWeek <= 3) return 'full_body';
    if (i.daysPerWeek == 4) return 'upper_lower';
    return 'push_pull_legs';
  }

  static const Map<String, List<String>> dayTemplates = {
    'full_body_a': ['squat', 'push_h', 'pull_h', 'hinge', 'core', 'calf'],
    'full_body_b': ['lunge', 'push_v', 'pull_v', 'hinge', 'core', 'balance'],
    'upper': ['push_h', 'pull_h', 'push_v', 'pull_v', 'arm:triceps', 'arm:biceps', 'core'],
    'lower': ['squat', 'hinge', 'lunge', 'calf', 'abduction', 'core'],
    'push': ['push_h', 'push_v', 'raise', 'arm:triceps', 'core'],
    'pull': ['pull_v', 'pull_h', 'arm:biceps', 'carry', 'core'],
    'legs': ['squat', 'hinge', 'lunge', 'calf', 'abduction', 'core'],
    'functional': ['squat', 'push_h', 'pull_h', 'balance', 'core', 'carry', 'posture', 'grip'],
    'cardio': ['cardio', 'core', 'balance'],
  };

  static List<String> daySequence(String split, int days) {
    switch (split) {
      case 'full_body':
        return List.generate(days, (k) => k.isEven ? 'full_body_a' : 'full_body_b');
      case 'upper_lower':
        return ['upper', 'lower', 'upper', 'lower'];
      case 'push_pull_legs':
        const base = ['push', 'pull', 'legs'];
        return List.generate(days, (k) => base[k % 3]);
      case 'cardio_mix':
        return List.generate(days, (k) => k.isEven ? 'cardio' : 'full_body_a');
      default:
        return List.generate(days, (_) => 'functional');
    }
  }

  static Prescription prescribe(Goal g, String level, {bool hold = false}) {
    final beg = level == 'beginner';
    if (hold) {
      final s = level == 'advanced' ? 45 : (beg ? 20 : 30);
      return Prescription(beg ? 2 : 3, s, s + 15, 3, 60, isHold: true);
    }
    switch (g) {
      case Goal.strength:
      case Goal.performance:
        return Prescription(beg ? 3 : 4, 4, 6, 2, 150);
      case Goal.buildMuscle:
      case Goal.gainMass:
      case Goal.toning:
        return Prescription(beg ? 2 : 3, 8, 12, beg ? 3 : 2, 90);
      case Goal.loseWeight:
      case Goal.burnFat:
        return Prescription(beg ? 2 : 3, 10, 15, 2, 60);
      case Goal.rehab:
      case Goal.seniorFunction:
      case Goal.balance:
      case Goal.posture:
      case Goal.flexibility:
      case Goal.injuryPrevention:
        return const Prescription(2, 8, 12, 3, 90);
      default:
        return Prescription(beg ? 2 : 3, 12, 20, 3, 45);
    }
  }

  bool _hasEquipment(Map<String, dynamic> ex, Set<String> eq) {
    final req = (ex['equipment'] as List).cast<String>();
    return req.contains('none') || req.any(eq.contains);
  }

  /// Excluded when a contraindication tag matches, or when the exercise itself
  /// was flagged by pain (restriction tag "ex:<id>").
  bool _allowed(Map<String, dynamic> ex, PlanInput i) =>
      !i.restrictions.contains('ex:${ex['id']}') &&
      SafetyEngine.exerciseAllowed((ex['contraindications'] as List).cast<String>(), i.restrictions);

  /// Pick the best exercise for a movement pattern.
  /// Returns {exercise, missingEquipment}.
  (Map<String, dynamic>?, bool) pick(String slot, PlanInput i, Set<String> used) {
    final parts = slot.split(':');
    final pattern = parts[0];
    final muscleHint = parts.length > 1 ? parts[1] : null;
    final lvl = levelNum(i.level);
    bool matches(Map<String, dynamic> e) {
      if (e['pattern'] != pattern) return false;
      if (muscleHint != null && !(e['primary'] as List).contains(muscleHint)) return false;
      if (used.contains(e['id'])) return false;
      if ((e['level'] as int) > lvl) return false;
      if (!_allowed(e, i)) return false;
      if (pattern == 'cardio' && (e['met'] as num) >= 7.5 && !i.hiitAllowed) return false;
      return true;
    }

    int score(Map<String, dynamic> e) =>
        (e['level'] as int) * 10 + (e['camera_rule'] != null ? 5 : 0);
    final cands = library.where(matches).toList()
      ..sort((a, b) {
        final s = score(b).compareTo(score(a));
        return s != 0 ? s : (a['id'] as String).compareTo(b['id'] as String);
      });
    final ok = cands.where((e) => _hasEquipment(e, i.equipment)).toList();
    if (ok.isNotEmpty) return (ok.first, false);
    if (cands.isNotEmpty) return (cands.first, true);
    return (null, false);
  }

  /// Load suggestion from e1RM via inverse Epley, rounded to 0.5 kg.
  static double? suggestedLoad(double? e1rm, int reps, int rir) {
    if (e1rm == null || e1rm <= 0) return null;
    final r = reps + rir;
    final load = e1rm / (1 + r / 30);
    return (load * 2).roundToDouble() / 2;
  }

  Map<String, dynamic> generate(PlanInput i) {
    final split = chooseSplit(i);
    final days = i.daysPerWeek.clamp(1, 6).toInt();
    final seq = daySequence(split, days);
    var missingCount = 0;
    final dayList = <Map<String, dynamic>>[];
    for (var d = 0; d < seq.length; d++) {
      final tpl = seq[d];
      final used = <String>{};
      final main = <Map<String, dynamic>>[];
      final muscles = <String>{};
      for (final slot in dayTemplates[tpl]!) {
        final (ex, missing) = pick(slot, i, used);
        if (ex == null) continue;
        used.add(ex['id'] as String);
        if (missing) missingCount++;
        final hold = ex['hold'] == true;
        final isCardio = ex['pattern'] == 'cardio';
        final p = prescribe(i.goal, i.level, hold: hold);
        final alts = (ex['alternatives'] as List)
            .cast<String>()
            .where((a) {
              final ax = library.where((e) => e['id'] == a);
              return ax.isNotEmpty && _hasEquipment(ax.first, i.equipment) && _allowed(ax.first, i);
            })
            .toList();
        muscles.addAll((ex['primary'] as List).cast<String>());
        main.add({
          'exercise_id': ex['id'],
          'sets': isCardio ? 1 : p.sets,
          'reps_min': isCardio ? math.max(10, i.minutesPerSession ~/ 2) : p.repsMin,
          'reps_max': isCardio ? math.max(10, i.minutesPerSession ~/ 2) : p.repsMax,
          'unit': isCardio ? 'min' : (hold ? 's' : 'reps'),
          'rir': p.rir,
          'rest_s': p.restS,
          'tempo': ex['tempo'],
          'load_kg': suggestedLoad(i.e1rm[ex['id']], p.repsMax, p.rir),
          'missing_equipment': missing,
          'alternatives': alts,
          'camera': ex['camera_rule'] != null,
        });
      }
      // Fit into available time.
      const warm = 6, cool = 5;
      int est() => warm + cool + main.fold<int>(0, (a, m) {
            if (m['unit'] == 'min') return a + (m['reps_max'] as int);
            final work = m['unit'] == 's' ? (m['reps_max'] as int) : 40;
            return a + ((m['sets'] as int) * (work + (m['rest_s'] as int)) / 60).ceil();
          });
      while (est() > i.minutesPerSession && main.length > 3) {
        main.removeLast();
      }
      final stretches = library
          .where((e) =>
              e['category'] == 'stretch' &&
              _allowed(e, i) &&
              (e['primary'] as List).any(muscles.contains))
          .map((e) => e['id'] as String)
          .toList()
        ..sort();
      dayList.add({
        'index': d,
        'template': tpl,
        'warmup': [
          {'exercise_id': 'march_in_place', 'minutes': 3},
          {'exercise_id': 'cat_cow', 'reps': 8},
          {'exercise_id': 'ankle_circles', 'reps': 10},
        ],
        'main': main,
        'cooldown': stretches.take(3).map((s) => {'exercise_id': s, 'seconds': 30}).toList(),
        'est_minutes': est(),
      });
    }
    return {
      'version': 1,
      'created': DateTime.now().toIso8601String(),
      'goal': i.goal.name,
      'level': i.level,
      'split': split,
      'days_per_week': days,
      'rest_days': 7 - days,
      'reassess_after_weeks': 4,
      'missing_equipment_count': missingCount,
      'progression': 'double_progression',
      'days': dayList,
      'changes': <Map<String, dynamic>>[],
    };
  }

  /// Double progression for the next session of one exercise.
  /// Returns {load, reps_target, decision}.
  static Map<String, dynamic> nextPrescription({
    required List<SetEntry> lastSets,
    required List<int> lastRir,
    required int repsMin,
    required int repsMax,
    required int targetRir,
    required double load,
    required bool lowerBody,
  }) {
    if (lastSets.isEmpty) {
      return {'load': load, 'decision': 'no_data'};
    }
    final allTop = lastSets.every((s) => s.reps >= repsMax);
    final anyBelow = lastSets.any((s) => s.reps < repsMin);
    final avgRir = lastRir.isEmpty
        ? targetRir.toDouble()
        : lastRir.reduce((a, b) => a + b) / lastRir.length;
    if (load <= 0) {
      // bodyweight: progress reps, then harder variant
      if (allTop && avgRir >= targetRir - 1) {
        return {'load': 0.0, 'reps_target': repsMax + 2, 'decision': 'add_reps_or_harder_variant'};
      }
      return {'load': 0.0, 'reps_target': repsMax, 'decision': 'keep'};
    }
    if (allTop && avgRir >= targetRir - 1) {
      final pct = lowerBody ? 0.05 : 0.025;
      var nl = ((load * (1 + pct)) * 2).roundToDouble() / 2;
      if (nl <= load) nl = load + 0.5;
      return {'load': nl, 'reps_target': repsMin, 'decision': 'increase_load'};
    }
    if (anyBelow && avgRir < targetRir - 1) {
      final nl = ((load * 0.95) * 2).roundToDouble() / 2;
      return {'load': nl, 'reps_target': repsMin, 'decision': 'reduce_load'};
    }
    return {'load': load, 'reps_target': repsMax, 'decision': 'keep_add_rep'};
  }

  /// Apply inference recommendations to a plan. Each change is logged with
  /// the rule that caused it. Never modifies safety limits.
  Map<String, dynamic> adapt(Map<String, dynamic> plan, List<Map<String, dynamic>> recs,
      PlanInput input) {
    final p = _deepCopy(plan);
    final changes = (p['changes'] as List).cast<Map<String, dynamic>>();
    for (final r in recs) {
      final action = r['action'];
      final ev = Map<String, dynamic>.from(r['evidence'] as Map? ?? {});
      if (action == 'deload_or_rest') {
        for (final d in (p['days'] as List)) {
          for (final m in (d['main'] as List)) {
            final s = m['sets'] as int;
            m['sets'] = math.max(1, (s * 0.6).round());
          }
        }
        changes.add({'rule': r['rule_id'], 'change': 'volume_reduced_40pct'});
      } else if (action == 'regress_exercise' || action == 'stop_exercise_refer') {
        final exId = (ev['fault_exercise'] ?? ev['pain_exercise']) as String?;
        if (exId == null) continue;
        for (final d in (p['days'] as List)) {
          final main = (d['main'] as List);
          for (var k = 0; k < main.length; k++) {
            if (main[k]['exercise_id'] != exId) continue;
            final alts = (main[k]['alternatives'] as List).cast<String>();
            final lvl = _level(exId);
            final easier = alts.where((a) => _level(a) <= lvl).toList();
            if (easier.isNotEmpty) {
              main[k]['exercise_id'] = easier.first;
              changes.add({'rule': r['rule_id'], 'change': 'replaced', 'from': exId, 'to': easier.first});
            } else if (action == 'stop_exercise_refer') {
              main.removeAt(k);
              k--;
              changes.add({'rule': r['rule_id'], 'change': 'removed', 'exercise': exId});
            }
          }
        }
      } else if (action == 'reorganize_plan') {
        final newDays = math.max(2, (p['days_per_week'] as int) - 1);
        if (newDays != p['days_per_week']) {
          final regenerated = generate(PlanInput(
            goal: input.goal,
            level: input.level,
            daysPerWeek: newDays,
            minutesPerSession: input.minutesPerSession,
            equipment: input.equipment,
            restrictions: input.restrictions,
            hiitAllowed: input.hiitAllowed,
            age: input.age,
            e1rm: input.e1rm,
          ));
          regenerated['changes'] = [
            ...changes,
            {'rule': r['rule_id'], 'change': 'days_reduced', 'to': newDays}
          ];
          return regenerated;
        }
      }
    }
    return p;
  }

  int _level(String id) {
    final e = library.where((x) => x['id'] == id);
    return e.isEmpty ? 1 : e.first['level'] as int;
  }

  static Map<String, dynamic> _deepCopy(Map<String, dynamic> m) =>
      Map<String, dynamic>.from(_copy(m) as Map);
  static dynamic _copy(dynamic v) {
    if (v is Map) {
      return Map<String, dynamic>.fromEntries(
          v.entries.map((e) => MapEntry(e.key.toString(), _copy(e.value))));
    }
    if (v is List) return v.map<dynamic>(_copy).toList();
    return v;
  }
}
