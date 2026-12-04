// AME Home Program Engine — clinic-to-home exercise programs (pure Dart,
// mirrored by reference/ame_ref/home_program.py).
// The specialist prescribes; the patient performs (camera-verified when the
// exercise has a camera rule, otherwise self-reported); the engine produces a
// weekly report for the specialist. It never changes the prescription.

/// Parsed dose: type reps | hold (seconds) | time (minutes), range [min, max].
class Dose {
  final String type;
  final double min, max;
  final double? holdEachS; // "10 × 5 s" → 10 reps holding 5 s each
  const Dose(this.type, this.min, this.max, {this.holdEachS});
  Map<String, dynamic> toJson() => {'type': type, 'min': min, 'max': max, 'hold_each_s': holdEachS};
}

class HomeProgramEngine {
  static final _range = RegExp(r'^\s*(\d+(?:\.\d+)?)\s*(?:[-–]\s*(\d+(?:\.\d+)?))?\s*(s|sec|ث|min|د|دقيقة)?\s*$');
  static final _repsHold = RegExp(r'^\s*(\d+)\s*[x×]\s*(\d+(?:\.\d+)?)\s*(s|ث)\s*$');

  /// Parse "10-12", "8", "20-30 s", "3-5 min", "10 × 5 s". Unknown → null.
  static Dose? parseDose(String? text) {
    if (text == null) return null;
    final rh = _repsHold.firstMatch(text);
    if (rh != null) {
      final n = double.parse(rh.group(1)!);
      return Dose('reps', n, n, holdEachS: double.parse(rh.group(2)!));
    }
    final m = _range.firstMatch(text);
    if (m == null) return null;
    final a = double.parse(m.group(1)!);
    final b = m.group(2) == null ? a : double.parse(m.group(2)!);
    final u = m.group(3);
    final type = (u == 's' || u == 'sec' || u == 'ث') ? 'hold' : ((u == 'min' || u == 'د' || u == 'دقيقة') ? 'time' : 'reps');
    return Dose(type, a < b ? a : b, a < b ? b : a);
  }

  /// Fraction (0..1+) of the prescribed minimum volume achieved in one log.
  /// reps: total reps / (sets × min); hold: total hold s / (sets × min);
  /// time: minutes / min.
  static double completion(Map<String, dynamic> item, Map<String, dynamic> log) {
    final d = parseDose(item['reps']?.toString());
    final sets = (item['sets'] as num?)?.toDouble() ?? 1;
    if (d == null) return (log['sets_done'] as num? ?? 0) >= sets ? 1.0 : ((log['sets_done'] as num? ?? 0) / sets);
    switch (d.type) {
      case 'hold':
        return ((log['hold_s'] as num?)?.toDouble() ?? 0) / (sets * d.min);
      case 'time':
        return ((log['minutes'] as num?)?.toDouble() ?? 0) / d.min;
      default:
        return ((log['reps'] as num?)?.toDouble() ?? 0) / (sets * d.min);
    }
  }

  static double _r1(double v) => (v * 10).roundToDouble() / 10;

  /// Weekly report.
  /// [items]: prescription entries {id, sets, reps, days_per_week}.
  /// [logs]: {date: 'yyyy-mm-dd', exercise_id, reps?, hold_s?, minutes?,
  ///          sets_done?, quality?, rom_deg?, source}.
  /// [pains]: {date, intensity, exercise_id?}.
  /// [daysObserved]: 1..7 (fewer for the current, unfinished week).
  static Map<String, dynamic> weeklyReport({
    required List<Map<String, dynamic>> items,
    required List<Map<String, dynamic>> logs,
    List<Map<String, dynamic>> pains = const [],
    int daysObserved = 7,
    int defaultDaysPerWeek = 5,
  }) {
    final days = daysObserved.clamp(0, 7);
    final perEx = <Map<String, dynamic>>[];
    var sumPrescribed = 0, sumDone = 0;
    final flags = <String>{};
    for (final it in items) {
      final id = it['id'] as String;
      final dpw = (it['days_per_week'] as num?)?.toInt() ?? defaultDaysPerWeek;
      final prescribed = (dpw * days / 7).round();
      final mine = logs.where((l) => l['exercise_id'] == id).toList()
        ..sort((a, b) => (a['date'] as String).compareTo(b['date'] as String));
      // Best completion per day.
      final byDay = <String, double>{};
      for (final l in mine) {
        final c = completion(it, l);
        if ((byDay[l['date'] as String] ?? -1) < c) byDay[l['date'] as String] = c;
      }
      final done = byDay.values.where((c) => c >= 0.8).length;
      final partial = byDay.values.where((c) => c < 0.8).length;
      sumPrescribed += prescribed;
      sumDone += done < prescribed ? done : prescribed;
      final q = mine.map((l) => (l['quality'] as num?)?.toDouble()).whereType<double>().toList();
      final rom = mine.map((l) => (l['rom_deg'] as num?)?.toDouble()).whereType<double>().toList();
      final cam = mine.where((l) => l['source'] == 'camera').length;
      final entry = <String, dynamic>{
        'exercise_id': id,
        'prescribed_sessions': prescribed,
        'done_sessions': done,
        'partial_sessions': partial,
        'adherence_pct': prescribed == 0 ? null : _r1((done < prescribed ? done : prescribed) / prescribed * 100),
        'avg_quality': q.isEmpty ? null : _r1(q.reduce((a, b) => a + b) / q.length),
        'quality_first': q.isEmpty ? null : q.first,
        'quality_last': q.isEmpty ? null : q.last,
        'rom_first': rom.isEmpty ? null : rom.first,
        'rom_last': rom.isEmpty ? null : rom.last,
        'camera_verified_pct': mine.isEmpty ? null : _r1(cam / mine.length * 100),
      };
      if (q.length >= 2 && q.last < q.first - 15) {
        entry['quality_drop'] = true;
        flags.add('quality_drop');
      }
      if (rom.length >= 2 && rom.last < rom.first - 10) {
        entry['rom_decline'] = true;
        flags.add('rom_decline');
      }
      perEx.add(entry);
    }
    final adherence = sumPrescribed == 0 ? null : _r1(sumDone / sumPrescribed * 100);
    final painVals = pains.map((p) => (p['intensity'] as num).toInt()).toList();
    final sortedPain = [...pains]..sort((a, b) => (a['date'] as String).compareTo(b['date'] as String));
    if (logs.isEmpty) flags.add('no_data');
    if (adherence != null && adherence < 50 && logs.isNotEmpty) flags.add('low_adherence');
    if (painVals.any((p) => p >= 7)) flags.add('pain_high');
    return {
      'days_observed': days,
      'adherence_pct': adherence,
      'sessions_prescribed': sumPrescribed,
      'sessions_done': sumDone,
      'pain_max': painVals.isEmpty ? null : painVals.reduce((a, b) => a > b ? a : b),
      'pain_first': sortedPain.isEmpty ? null : (sortedPain.first['intensity'] as num).toInt(),
      'pain_last': sortedPain.isEmpty ? null : (sortedPain.last['intensity'] as num).toInt(),
      'exercises': perEx,
      'flags': flags.toList()..sort(),
    };
  }

  /// Convert a camera-coach result to a home-program log.
  static Map<String, dynamic> logFromCamera(String caseKey, String exerciseId, Map<String, dynamic> res, DateTime when) {
    final sets = ((res['sets'] as List?) ?? const []).cast<Map>();
    final reps = sets.fold<int>(0, (a, s) => a + ((s['reps'] as num?)?.toInt() ?? 0));
    final hold = sets.fold<double>(0, (a, s) => a + ((s['hold_s'] as num?)?.toDouble() ?? 0));
    final qs = sets.map((s) => (s['avg_quality'] as num?)?.toDouble()).whereType<double>().toList();
    final roms = [
      for (final s in sets)
        for (final r in ((s['rep_log'] as List?) ?? const [])) ((r as Map)['rom_deg'] as num).toDouble()
    ];
    return {
      'case': caseKey,
      'date': when.toIso8601String().substring(0, 10),
      'exercise_id': exerciseId,
      'sets_done': sets.length,
      'reps': reps,
      'hold_s': _r1(hold),
      'quality': qs.isEmpty ? null : _r1(qs.reduce((a, b) => a + b) / qs.length),
      'rom_deg': roms.isEmpty ? null : _r1(roms.reduce((a, b) => a + b) / roms.length),
      'source': 'camera',
    };
  }
}
