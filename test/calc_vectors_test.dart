import 'package:ame_smart_fitness_ai/engines/calc_engine.dart';
import 'package:flutter_test/flutter_test.dart';
import 'vectors.dart';

Sex sex(String s) => s == 'male' ? Sex.male : Sex.female;
EnergyMode mode(String s) => EnergyMode.values.firstWhere((m) => m.name == s);

dynamic call(String fn, List a) {
  switch (fn) {
    case 'bmi':
      final r = CalcEngine.bmi(d(a[0]), d(a[1]));
      return {'bmi': r.bmi, 'category': r.category};
    case 'bmr_mifflin':
      return CalcEngine.bmrMifflin(sex(a[0]), d(a[1]), d(a[2]), a[3] as int);
    case 'bmr_harris':
      return CalcEngine.bmrHarrisBenedict(sex(a[0]), d(a[1]), d(a[2]), a[3] as int);
    case 'bmr_katch':
      return CalcEngine.bmrKatch(d(a[0]), d(a[1]));
    case 'tdee':
      return CalcEngine.tdee(d(a[0]), a[1] as String);
    case 'target_calories':
      return CalcEngine.targetCalories(tdee: d(a[0]), bmr: d(a[1]), sex: sex(a[2]), mode: mode(a[3]), level: a[4] as String);
    case 'macros':
      return CalcEngine.macros(kcal: d(a[0]), weightKg: d(a[1]), heightCm: d(a[2]), goal: goalFromName(a[3] as String), age: a[4] as int).toJson();
    case 'fluids_ml':
      return CalcEngine.fluidsMl(d(a[0]), d(a[1]));
    case 'activity_kcal':
      return CalcEngine.activityKcal(d(a[0]), d(a[1]), d(a[2]));
    case 'estimate_1rm':
      return CalcEngine.estimate1RM(d(a[0]), a[1] as int, rir: a[2] as int);
    case 'epley':
      return CalcEngine.epley1RM(d(a[0]), a[1] as int);
    case 'brzycki':
      return CalcEngine.brzycki1RM(d(a[0]), a[1] as int);
    case 'adherence_pct':
      return CalcEngine.adherencePct(a[0] as int, a[1] as int);
    case 'goal_progress_pct':
      return CalcEngine.goalProgressPct(d(a[0]), d(a[1]), d(a[2]));
    case 'linear_slope':
      return CalcEngine.linearSlope((a[0] as List).map(d).toList(), (a[1] as List).map(d).toList());
    case 'weekly_weight_change_kg':
      return CalcEngine.weeklyWeightChangeKg(d(a[0]));
    case 'waist_to_height':
      return CalcEngine.waistToHeight(d(a[0]), d(a[1]));
    case 'session_load':
      return CalcEngine.sessionLoad(d(a[0]), d(a[1]));
    case 'volume_load':
      return CalcEngine.volumeLoad([for (final s in a[0] as List) SetEntry(s[0] as int, d(s[1]))]);
    case 'intensity_pct':
      return CalcEngine.intensityPct(d(a[0]), d(a[1]));
  }
  throw UnimplementedError(fn);
}

void expectSame(dynamic got, dynamic exp, String label) {
  if (exp is num) {
    expect(got, isA<num>(), reason: label);
    expect((got as num).toDouble(), closeTo(exp.toDouble(), 1e-9), reason: label);
  } else if (exp is Map) {
    for (final k in exp.keys) {
      expectSame((got as Map)[k], exp[k], '$label.$k');
    }
  } else {
    expect(got, exp, reason: label);
  }
}

void main() {
  final cases = loadJson('test_vectors/calc_vectors.json') as List;
  test('vector count', () => expect(cases.length, greaterThan(40)));
  for (final c in cases) {
    test('${c['fn']}${c['args']}', () => expectSame(call(c['fn'] as String, c['args'] as List), c['expected'], c['fn'] as String));
  }
  test('invalid inputs throw', () {
    expect(() => CalcEngine.bmi(0, 170), throwsArgumentError);
    expect(() => CalcEngine.tdee(1500, 'unknown'), throwsArgumentError);
    expect(() => CalcEngine.epley1RM(50, 0), throwsArgumentError);
  });
}
