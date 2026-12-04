import 'package:ame_smart_fitness_ai/engines/admin_engine.dart';
import 'package:ame_smart_fitness_ai/engines/inference_engine.dart';
import 'package:ame_smart_fitness_ai/engines/nutrition_engine.dart';
import 'package:ame_smart_fitness_ai/engines/progress_engine.dart';
import 'package:ame_smart_fitness_ai/engines/rehab_engine.dart';
import 'package:ame_smart_fitness_ai/engines/safety_engine.dart';
import 'package:flutter_test/flutter_test.dart';
import 'vectors.dart';

String _title(String s) => s.length > 60 ? s.substring(0, 60) : s;

void main() {
  group('inference (real rules.json)', () {
    final rules = ((loadJson('assets/data/rules.json') as Map)['rules'] as List).cast<Map<String, dynamic>>();
    test('all bundled rules validate', () {
      for (final r in rules) {
        expect(InferenceEngine.validateRule(r), isEmpty, reason: r['id'] as String);
      }
    });
    for (final v in loadJson('test_vectors/inference_vectors.json') as List) {
      test(v['name'], () {
        final out = InferenceEngine(rules).run(Map<String, dynamic>.from(v['metrics'] as Map));
        final exp = v['expected'] as List;
        expect(out.map((r) => r.ruleId).toList(), exp.map((e) => e['rule_id']).toList());
        for (var i = 0; i < exp.length; i++) {
          expect(out[i].confidence, closeTo(d(exp[i]['confidence']), 1e-9));
          expect(out[i].missing, (exp[i]['missing'] as List).cast<String>());
          expect(out[i].evidence.keys.toList()..sort(), (exp[i]['evidence_keys'] as List).cast<String>());
        }
      });
    }
    test('validation rejects malformed rules', () {
      expect(InferenceEngine.validateRule({'id': 'x'}), isNotEmpty);
      expect(InferenceEngine.validateRule({'id': 'x', 'when': {'metric': 'a', 'op': '~'}, 'action': 'a', 'text_ar': '', 'text_en': ''}), contains('bad op ~'));
      expect(InferenceEngine.validateRule({'id': 'x', 'when': {'metric': 'a', 'op': '>'}, 'action': 'a', 'text_ar': '', 'text_en': '', 'confidence_base': 2}),
          contains('confidence_base must be 0..1'));
    });
  });

  group('safety', () {
    for (final v in loadJson('test_vectors/safety_vectors.json') as List) {
      test('${v['fn']} ${v.toString().substring(0, v.toString().length.clamp(0, 70))}', () {
        switch (v['fn']) {
          case 'screen':
            final r = SafetyEngine.screen(Map<String, bool>.from(v['answers'] as Map), age: v['age'] as int);
            expect(r.level.name, v['level']);
            expect(r.reasons, (v['reasons'] as List).cast<String>());
            break;
          case 'symptoms':
            final r = SafetyEngine.evaluateSymptoms((v['symptoms'] as List).cast<String>().toSet());
            expect(r.level.name, v['level']);
            expect(r.reasons, (v['reasons'] as List).cast<String>());
            break;
          case 'pain':
            expect(SafetyEngine.evaluatePain(v['intensity'] as int, type: v['type'] as String).level.name, v['level']);
            break;
          case 'hiit':
            expect(
                SafetyEngine.hiitAllowed(
                    screening: SafetyLevel.values.firstWhere((l) => l.name == v['screening']),
                    level: v['level'] as String,
                    age: v['age'] as int,
                    conditions: (v['conditions'] as List).cast<String>().toSet()),
                v['allowed']);
            break;
          case 'rehab_usable':
            expect(SafetyEngine.rehabProtocolUsable(v['risk'] as String, v['approved_by'] as String?), v['usable']);
        }
      });
    }
    test('emergency always blocks training', () {
      expect(SafetyEngine.evaluateSymptoms({'chest_pain'}).allowsTraining, isFalse);
      expect(SafetyEngine.screen({'heart_condition': true}).allowsTraining, isFalse);
    });
  });

  group('readiness', () {
    for (final v in loadJson('test_vectors/readiness_vectors.json') as List) {
      test('${v['args']}', () {
        final a = Map<String, dynamic>.from(v['args'] as Map);
        double? g(String k) => a[k] == null ? null : d(a[k]);
        final r = ProgressEngine.readiness(
            DailyLog(DateTime(2026), sleepH: g('sleep_h'), fatigue: g('fatigue'), soreness: g('soreness'), stress: g('stress'), restingHr: g('rhr')),
            rhrBaseline: g('rhr_base'));
        expect(r, v['expected'] == null ? isNull : closeTo(d(v['expected']), 1e-9));
      });
    }
  });

  group('nutrition (real foods.json)', () {
    final foods = ((loadJson('assets/data/foods.json') as Map)['foods'] as List).map((e) => Food.fromJson(Map<String, dynamic>.from(e as Map))).toList();
    final ne = NutritionEngine(foods);
    for (final v in loadJson('test_vectors/nutrition_vectors.json') as List) {
      test(_title('${v['items']}'), () {
        final items = (v['items'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
        final got = (v['servings'] != null ? ne.recipePerServing(items, v['servings'] as int) : ne.total(items)).toJson();
        for (final k in (v['expected'] as Map).keys) {
          expect(got[k], closeTo(d(v['expected'][k]), 1e-9), reason: k as String);
        }
      });
    }
    test('photo labels give suggestions only (no grams inferred from image)', () {
      final s = ne.suggestFromLabels(['rice', 'Bread']);
      for (final x in s) {
        final f = foods.firstWhere((f) => f.id == x['food_id']);
        expect(x['suggested_grams'], f.servingG);
      }
    });
    test('weekly plan respects allergies', () {
      final allergen = foods.firstWhere((f) => f.allergens.isNotEmpty).allergens.first;
      final w = ne.buildWeek(target: const Nutrients(2000, 120, 230, 65), allergies: {allergen});
      for (final day in w['days'] as List) {
        for (final items in (day['meals'] as Map).values) {
          for (final it in items as List) {
            expect(foods.firstWhere((f) => f.id == it['food_id']).allergens.contains(allergen), isFalse);
          }
        }
      }
    });
  });

  group('rehab', () {
    for (final v in loadJson('test_vectors/rehab_vectors.json') as List) {
      test('progress ${v['case']['sessions_planned']}', () {
        final got = RehabEngine.progress(Map<String, dynamic>.from(v['case'] as Map));
        final exp = v['expected'] as Map;
        for (final k in exp.keys) {
          final e = exp[k];
          expect(got[k], e == null ? isNull : (e is num ? closeTo(e.toDouble(), 1e-9) : e), reason: k as String);
        }
      });
    }
    test('AI can never assign; high-risk needs approval; consent required', () {
      final high = {'id': 'p', 'risk_level': 'high', 'approved_by': null};
      expect(RehabEngine.canAssign(actorRole: Role.physiotherapist, protocol: high, hasConsent: true).code, 'needs_approval');
      expect(RehabEngine.canAssign(actorRole: Role.physiotherapist, protocol: {...high, 'approved_by': 'pt'}, hasConsent: true, byAi: true).code, 'ai_forbidden');
      expect(RehabEngine.canAssign(actorRole: Role.coach, protocol: {...high, 'approved_by': 'pt'}, hasConsent: true).code, 'not_specialist');
      expect(RehabEngine.canAssign(actorRole: Role.occupationalTherapist, protocol: {...high, 'approved_by': 'pt'}, hasConsent: false).code, 'no_consent');
      expect(RehabEngine.canAssign(actorRole: Role.occupationalTherapist, protocol: {...high, 'approved_by': 'pt'}, hasConsent: true).allowed, isTrue);
      expect(() => RehabEngine.approve(high, Role.user, 'u'), throwsStateError);
    });
  });
}
