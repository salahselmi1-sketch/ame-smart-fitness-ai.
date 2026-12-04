import 'package:ame_smart_fitness_ai/engines/admin_engine.dart';
import 'package:ame_smart_fitness_ai/engines/calc_engine.dart';
import 'package:ame_smart_fitness_ai/engines/plan_engine.dart';
import 'package:ame_smart_fitness_ai/engines/reporting_engine.dart';
import 'package:flutter_test/flutter_test.dart';
import 'dart:convert';
import 'vectors.dart';

void main() {
  final lib = ((loadJson('assets/data/exercises.json') as Map)['exercises'] as List).cast<Map<String, dynamic>>();
  final byId = {for (final e in lib) e['id'] as String: e};
  final engine = PlanEngine(lib);

  List<Map<String, dynamic>> mains(Map<String, dynamic> p) =>
      [for (final d in p['days'] as List) ...(d['main'] as List).cast<Map<String, dynamic>>()];

  group('exercise library integrity', () {
    test('ids unique, alternatives & muscles exist', () {
      expect(byId.length, lib.length);
      final muscles = ((loadJson('assets/data/muscles.json') as Map)['muscles'] as List).map((m) => m['id']).toSet();
      for (final e in lib) {
        for (final a in e['alternatives'] as List) {
          expect(byId.containsKey(a), isTrue, reason: '${e['id']} → $a');
        }
        for (final m in [...e['primary'] as List, ...(e['secondary'] as List? ?? const [])]) {
          expect(muscles.contains(m), isTrue, reason: '${e['id']} muscle $m');
        }
      }
    });
    test('camera rules referenced by exercises exist', () {
      final rules = ((loadJson('assets/data/pose_rules.json') as Map)['rules'] as Map).keys.toSet();
      for (final e in lib.where((e) => e['camera_rule'] != null)) {
        expect(rules.contains(e['camera_rule']), isTrue, reason: e['id'] as String);
      }
    });
  });

  group('plan generation', () {
    for (final goal in Goal.values) {
      for (final level in ['beginner', 'intermediate', 'advanced']) {
        for (final days in [2, 3, 4, 5]) {
          test('${goal.name}/$level/$days d', () {
            final input = PlanInput(goal: goal, level: level, daysPerWeek: days, minutesPerSession: 40, equipment: {'none', 'chair'},
                restrictions: {'knee_injury_acute'}, hiitAllowed: false, age: 35);
            final p = engine.generate(input);
            expect((p['days'] as List).length, days);
            for (final m in mains(p)) {
              final ex = byId[m['exercise_id']]!;
              expect((ex['contraindications'] as List).contains('knee_injury_acute'), isFalse, reason: ex['id'] as String);
              expect((ex['level'] as int) <= levelNum(level), isTrue);
              if (ex['pattern'] == 'cardio') expect((ex['met'] as num) < 7.5, isTrue, reason: 'HIIT excluded');
              expect(m['sets'] as int, greaterThan(0));
            }
            // deterministic
            final p2 = engine.generate(input);
            expect(jsonEncode(mains(p2)), jsonEncode(mains(p)));
          });
        }
      }
    }
    test('older adults get the functional split', () {
      expect(PlanEngine.chooseSplit(const PlanInput(goal: Goal.buildMuscle, level: 'beginner', daysPerWeek: 3, minutesPerSession: 30, equipment: {'none'}, age: 70)),
          'functional');
    });
    test('double progression', () {
      final up = PlanEngine.nextPrescription(lastSets: const [SetEntry(12, 40), SetEntry(12, 40)], lastRir: const [2, 2], repsMin: 8, repsMax: 12, targetRir: 2, load: 40, lowerBody: true);
      expect(up['decision'], 'increase_load');
      expect(up['load'], 42.0);
      final down = PlanEngine.nextPrescription(lastSets: const [SetEntry(6, 40)], lastRir: const [0], repsMin: 8, repsMax: 12, targetRir: 2, load: 40, lowerBody: false);
      expect(down['decision'], 'reduce_load');
    });
    test('adapt: deload reduces volume and logs the rule', () {
      final input = PlanInput(goal: Goal.fitness, level: 'beginner', daysPerWeek: 3, minutesPerSession: 45, equipment: {'none'});
      final p = engine.generate(input);
      final a = engine.adapt(p, [{'rule_id': 'excessive_fatigue', 'action': 'deload_or_rest', 'evidence': {}}], input);
      expect((a['changes'] as List).first['rule'], 'excessive_fatigue');
      final before = mains(p).fold<int>(0, (s, m) => s + (m['sets'] as int));
      final after = mains(a).fold<int>(0, (s, m) => s + (m['sets'] as int));
      expect(after, lessThan(before));
    });
  });

  group('admin / RBAC / AI policy', () {
    test('roles', () {
      expect(Rbac.can(Role.superAdmin, Perm.editRules), isTrue);
      expect(Rbac.can(Role.admin, Perm.editAiPolicy), isFalse);
      expect(Rbac.can(Role.coach, Perm.manageUsers), isFalse);
      expect(Rbac.canAssignRole(Role.admin, Role.superAdmin), isFalse);
      expect(Rbac.canAssignRole(Role.user, Role.user), isFalse);
    });
    test('professional needs consent for each scope', () {
      final g = [{'client_id': 5, 'grantee_id': 9, 'scope': 'training', 'revoked': false}];
      expect(Rbac.canAccessClient(actorRole: Role.coach, actorId: 9, clientId: 5, scope: 'training', grants: g), isTrue);
      expect(Rbac.canAccessClient(actorRole: Role.coach, actorId: 9, clientId: 5, scope: 'nutrition', grants: g), isFalse);
      expect(Rbac.canAccessClient(actorRole: Role.coach, actorId: 8, clientId: 5, scope: 'training', grants: g), isFalse);
      expect(Rbac.canAccessClient(actorRole: Role.user, actorId: 9, clientId: 5, scope: 'training', grants: g), isFalse);
      g.first['revoked'] = true;
      expect(Rbac.canAccessClient(actorRole: Role.coach, actorId: 9, clientId: 5, scope: 'training', grants: g), isFalse);
    });
    test('AI policy can never enable forbidden capabilities', () {
      final p = AiPolicy(enabled: {'edit_rules', 'diagnose', 'explain_recommendation'});
      expect(p.allows('edit_rules'), isFalse);
      expect(p.allows('diagnose'), isFalse);
      expect(p.allows('explain_recommendation'), isTrue);
      expect(p.composeSystemPrompt().startsWith(AiPolicy.lockedPreamble), isTrue);
    });
    test('PBKDF2 hash/verify', () {
      final h = Pbkdf2.hashSecret('123456', iterations: 1000);
      expect(Pbkdf2.verify('123456', h), isTrue);
      expect(Pbkdf2.verify('654321', h), isFalse);
    });
    test('versioned store rollback', () {
      final v = VersionedStore();
      v.put('rule', 'r1', {'x': 1}, actor: 'a');
      v.put('rule', 'r1', {'x': 2}, actor: 'a');
      final rb = v.rollback('rule', 'r1', 1, actor: 'owner')!;
      expect(rb['version'], 3);
      expect(rb['data'], {'x': 1});
      expect(rb['reason'], 'rollback_to_v1');
    });
  });

  test('CSV escaping', () {
    final csv = utf8.decode(ReportingEngine.csv(const ReportTable('t', ['a', 'b'], [['x,y', 'he said "hi"']])));
    expect(csv.contains('"x,y"'), isTrue);
    expect(csv.contains('"he said ""hi"""'), isTrue);
  });
}
