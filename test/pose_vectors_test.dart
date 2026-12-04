import 'package:ame_smart_fitness_ai/engines/pose/pose_core.dart';
import 'package:ame_smart_fitness_ai/engines/pose/posture.dart';
import 'package:flutter_test/flutter_test.dart';
import 'vectors.dart';

Pose toPose(Map m) => {for (final e in m.entries) e.key as String: Landmark(d(e.value[0]), d(e.value[1]), d(e.value[2]))};

void main() {
  final rules = (loadJson('assets/data/pose_rules.json') as Map)['rules'] as Map;
  final vecs = loadJson('test_vectors/pose_vectors.json') as List;

  test('angle math', () {
    expect(angleDeg(const Landmark(0, 0), const Landmark(0, 1), const Landmark(1, 1)), closeTo(90, 1e-9));
    expect(angleDeg(const Landmark(0, 0), const Landmark(0, 1), const Landmark(0, 2)), closeTo(180, 1e-9));
    expect(angleFromVertical(const Landmark(0, 1), const Landmark(0, 0)), closeTo(0, 1e-9));
  });

  for (final v in vecs) {
    test('pose: ${v['name']} — ${v['note']}', () {
      final rc = RepCounter(ExerciseRule.fromJson(v['rule_id'] as String, Map<String, dynamic>.from(rules[v['rule_id']] as Map)));
      final actions = [...(v['actions'] as List)]..sort((a, b) => (a['t'] as int).compareTo(b['t'] as int));
      final events = <List<Object>>[];
      var ai = 0;
      for (final f in v['frames'] as List) {
        final t = f['t'] as int;
        while (ai < actions.length && (actions[ai]['t'] as int) <= t) {
          if (actions[ai]['do'] == 'resume') rc.resume();
          ai++;
        }
        for (final e in rc.process(t, toPose(f['pose'] as Map)).events) {
          events.add([t, e]);
        }
      }
      final exp = v['expected'] as Map;
      expect(rc.reps, exp['reps']);
      expect(rc.partials, exp['partials']);
      expect(rc.holdSeconds, closeTo(d(exp['hold_s']), 0.011));
      expect(rc.faultTotals, Map<String, int>.from(exp['faults'] as Map));
      expect(rc.state.name, exp['final_state']);
      expect(events, [for (final e in exp['events'] as List) [e[0], e[1]]]);
      final log = exp['rep_log'] as List;
      expect(rc.repLog.length, log.length);
      for (var i = 0; i < log.length; i++) {
        expect(rc.repLog[i].quality, log[i]['quality']);
        expect(rc.repLog[i].durationS, closeTo(d(log[i]['duration_s']), 0.011));
        expect(rc.repLog[i].romDeg, closeTo(d(log[i]['rom_deg']), 0.011));
        expect(rc.repLog[i].faults, (log[i]['faults'] as List).cast<String>());
      }
    });
  }

  test('posture indicators unavailable when joints hidden', () {
    final r = analyzeFront(const {});
    expect(r.every((x) => x.status == 'unavailable'), isTrue);
  });

  test('posture: level shoulders are ok, tilted shoulders flagged', () {
    final p = <String, Landmark>{
      'left_shoulder': const Landmark(0.4, 0.3), 'right_shoulder': const Landmark(0.6, 0.3),
      'left_hip': const Landmark(0.42, 0.55), 'right_hip': const Landmark(0.58, 0.55),
    };
    expect(analyzeFront(p).firstWhere((x) => x.code == 'shoulder_level').status, 'ok');
    p['right_shoulder'] = const Landmark(0.6, 0.33);
    expect(analyzeFront(p).firstWhere((x) => x.code == 'shoulder_level').status, 'notice');
  });
}
