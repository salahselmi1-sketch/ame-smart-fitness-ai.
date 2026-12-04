import 'package:ame_smart_fitness_ai/engines/nutrition_engine.dart';
import 'package:ame_smart_fitness_ai/engines/ramadan_engine.dart';
import 'package:flutter_test/flutter_test.dart';
import 'vectors.dart';

void expectNear(dynamic got, dynamic exp, String why) {
  if (exp == null) {
    expect(got, isNull, reason: why);
  } else if (exp is num) {
    expect((got as num).toDouble(), closeTo(exp.toDouble(), 1e-6), reason: why);
  } else if (exp is Map) {
    for (final k in exp.keys) {
      expectNear((got as Map)[k], exp[k], '$why.$k');
    }
  } else if (exp is List) {
    expect((got as List).length, exp.length, reason: why);
    for (var i = 0; i < exp.length; i++) {
      expectNear(got[i], exp[i], '$why[$i]');
    }
  } else {
    expect(got, exp, reason: why);
  }
}

void main() {
  group('Ramadan engine (shared vectors)', () {
    for (final v in loadJson('test_vectors/ramadan_vectors.json') as List) {
      test('${v['fn']} ${v['args']}', () {
        if (v['fn'] == 'times') {
          final a = v['args'] as List;
          final got = PrayerTimes.compute(a[0] as int, a[1] as int, a[2] as int, d(a[3]), d(a[4]), d(a[5]),
              method: v['method'] as String, adjust: Map<String, int>.from(v['adjust'] as Map), ramadan: v['ramadan'] as bool);
          final exp = v['expected'] as Map;
          expect(got.keys.toSet(), exp.keys.toSet());
          for (final k in exp.keys) {
            expect(got[k], exp[k] == null ? isNull : closeTo(d(exp[k]), 1e-9), reason: k as String);
          }
        } else {
          final a = Map<String, dynamic>.from(v['args'] as Map);
          final got = RamadanEngine.planDay(
            fajr: d(a['fajr']),
            maghrib: d(a['maghrib']),
            isha: a['isha'] == null ? null : d(a['isha']),
            fluidsMl: d(a['fluids_ml']),
            fasting: a['fasting'] as bool? ?? true,
            level: a['level'] as String? ?? 'beginner',
            age: a['age'] as int? ?? 30,
            screening: a['screening'] as String? ?? 'ok',
            risk: ((a['risk'] as List?) ?? const []).cast<String>().toSet(),
            sleepAt: a['sleep_at'] == null ? 23.5 : d(a['sleep_at']),
          );
          expectNear(got, v['expected'], 'plan');
        }
      });
    }
    test('hh:mm formatting and day-of-Ramadan', () {
      expect(PrayerTimes.hhmm(4.5), '04:30');
      expect(PrayerTimes.hhmm(23.999), '00:00');
      expect(RamadanEngine.dayOf(DateTime(2027, 2, 8), 30, DateTime(2027, 2, 8, 23)), 1);
      expect(RamadanEngine.dayOf(DateTime(2027, 2, 8), 30, DateTime(2027, 3, 9)), 30);
      expect(RamadanEngine.dayOf(DateTime(2027, 2, 8), 29, DateTime(2027, 3, 9)), isNull);
      expect(RamadanEngine.dayOf(DateTime(2027, 2, 8), 30, DateTime(2027, 2, 7)), isNull);
    });
  });

  group('Meal plans incl. Ramadan & traditional dishes (shared vectors)', () {
    final foods = ((loadJson('assets/data/foods.json') as Map)['foods'] as List).map((e) => Food.fromJson(Map<String, dynamic>.from(e as Map))).toList();
    final ne = NutritionEngine(foods);
    for (final v in loadJson('test_vectors/mealplan_vectors.json') as List) {
      test('kcal ${v['target']['kcal']} day ${v['day']} ramadan=${v['ramadan']} dishes=${v['local_dishes']} ${v['allergies']}', () {
        final tg = v['target'] as Map;
        final got = ne.buildDay(
          target: Nutrients(d(tg['kcal']), d(tg['protein']), d(tg['carb']), d(tg['fat'])),
          dayIndex: v['day'] as int,
          allergies: (v['allergies'] as List).cast<String>().toSet(),
          ramadan: v['ramadan'] as bool,
          localDishes: v['local_dishes'] as bool,
        );
        final exp = v['expected'] as Map;
        final em = exp['meals'] as Map, gm = got['meals'] as Map;
        expect(gm.keys.toList(), em.keys.toList());
        for (final k in em.keys) {
          expect([for (final i in gm[k] as List) [i['food_id'], i['grams']]], [for (final i in em[k] as List) [i['food_id'], d(i['grams'])]], reason: k as String);
        }
        expectNear(got['total'], exp['total'], 'total');
        expectNear(got['kcal_deviation_pct'], exp['kcal_deviation_pct'], 'dev');
      });
    }
  });
}
