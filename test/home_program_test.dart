import 'package:ame_smart_fitness_ai/engines/home_program_engine.dart';
import 'package:flutter_test/flutter_test.dart';
import 'vectors.dart';

void same(dynamic got, dynamic exp, String why) {
  if (exp == null) {
    expect(got, isNull, reason: why);
  } else if (exp is num) {
    expect((got as num).toDouble(), closeTo(exp.toDouble(), 1e-9), reason: why);
  } else if (exp is Map) {
    expect((got as Map).keys.toSet(), exp.keys.toSet(), reason: why);
    for (final k in exp.keys) {
      same(got[k], exp[k], '$why.$k');
    }
  } else if (exp is List) {
    expect((got as List).length, exp.length, reason: why);
    for (var i = 0; i < exp.length; i++) {
      same(got[i], exp[i], '$why[$i]');
    }
  } else {
    expect(got, exp, reason: why);
  }
}

void main() {
  final v = loadJson('test_vectors/home_program_vectors.json') as Map;
  for (final dz in v['doses'] as List) {
    test('parseDose "${dz[0]}"', () => same(HomeProgramEngine.parseDose(dz[0] as String)?.toJson(), dz[1], 'dose'));
  }
  for (final (i, r) in (v['reports'] as List).indexed) {
    test('weekly report #$i (days ${r['days']})', () {
      List<Map<String, dynamic>> l(String k) => (r[k] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
      same(HomeProgramEngine.weeklyReport(items: l('items'), logs: l('logs'), pains: l('pains'), daysObserved: r['days'] as int), r['expected'], 'report');
    });
  }
  test('camera result → log', () {
    final log = HomeProgramEngine.logFromCamera('7', 'glute_bridge', {
      'sets': [
        {'reps': 10, 'hold_s': 0, 'avg_quality': 90, 'rep_log': [{'rom_deg': 60.0}, {'rom_deg': 58.0}]},
        {'reps': 9, 'hold_s': 0, 'avg_quality': 80, 'rep_log': [{'rom_deg': 56.0}]},
      ]
    }, DateTime(2027, 1, 5, 18));
    expect(log['reps'], 19);
    expect(log['sets_done'], 2);
    expect(log['quality'], 85.0);
    expect(log['rom_deg'], 58.0);
    expect(log['date'], '2027-01-05');
    expect(log['source'], 'camera');
  });
}
