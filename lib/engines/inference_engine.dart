// AME Inference Engine — deterministic, owner-editable rules.
// Rules live in assets/data/rules.json and can be overridden by the owner from
// the admin panel (versioned, audited). The AI layer can only *explain*;
// it can never create, edit or bypass rules (see AdminEngine / AiGuard).

class Recommendation {
  final String ruleId;
  final String action;
  final String textAr;
  final String textEn;
  final int priority; // higher = more important
  final double confidence; // 0..1
  final Map<String, dynamic> evidence; // metric -> value used
  final List<String> missing; // evidence metrics that were unavailable
  const Recommendation({
    required this.ruleId,
    required this.action,
    required this.textAr,
    required this.textEn,
    required this.priority,
    required this.confidence,
    required this.evidence,
    required this.missing,
  });
  Map<String, dynamic> toJson() => {
        'rule_id': ruleId,
        'action': action,
        'text_ar': textAr,
        'text_en': textEn,
        'priority': priority,
        'confidence': confidence,
        'evidence': evidence,
        'missing': missing,
      };
}

class InferenceEngine {
  final List<Map<String, dynamic>> rules;
  InferenceEngine(this.rules);

  /// Validates a rule definition. Returns a list of errors (empty = valid).
  static List<String> validateRule(Map<String, dynamic> r) {
    final e = <String>[];
    for (final k in ['id', 'when', 'action', 'text_ar', 'text_en']) {
      if (!r.containsKey(k)) e.add('missing $k');
    }
    final cb = r['confidence_base'];
    if (cb != null && (cb is! num || cb < 0 || cb > 1)) {
      e.add('confidence_base must be 0..1');
    }
    if (r['when'] is Map) {
      _validateCond(r['when'] as Map<String, dynamic>, e);
    }
    return e;
  }

  static const _ops = {'>', '>=', '<', '<=', '==', '!=', 'in', 'exists'};

  static void _validateCond(Map<String, dynamic> c, List<String> e) {
    if (c.containsKey('all') || c.containsKey('any')) {
      final list = (c['all'] ?? c['any']);
      if (list is! List) {
        e.add('all/any must be list');
        return;
      }
      for (final x in list) {
        _validateCond(Map<String, dynamic>.from(x as Map), e);
      }
    } else if (c.containsKey('not')) {
      _validateCond(Map<String, dynamic>.from(c['not'] as Map), e);
    } else {
      if (c['metric'] is! String) e.add('condition missing metric');
      if (!_ops.contains(c['op'])) e.add('bad op ${c['op']}');
    }
  }

  /// Evaluate a condition. Missing metric => condition is false (never guess).
  static bool evalCond(Map<String, dynamic> c, Map<String, dynamic> m) {
    if (c.containsKey('all')) {
      return (c['all'] as List)
          .every((x) => evalCond(Map<String, dynamic>.from(x as Map), m));
    }
    if (c.containsKey('any')) {
      return (c['any'] as List)
          .any((x) => evalCond(Map<String, dynamic>.from(x as Map), m));
    }
    if (c.containsKey('not')) {
      return !evalCond(Map<String, dynamic>.from(c['not'] as Map), m);
    }
    final key = c['metric'] as String;
    final op = c['op'] as String;
    if (op == 'exists') return m[key] != null;
    final v = m[key];
    if (v == null) return false;
    final t = c['value'];
    switch (op) {
      case '==':
        return v == t;
      case '!=':
        return v != t;
      case 'in':
        return (t as List).contains(v);
    }
    if (v is! num || t is! num) return false;
    switch (op) {
      case '>':
        return v > t;
      case '>=':
        return v >= t;
      case '<':
        return v < t;
      case '<=':
        return v <= t;
    }
    return false;
  }

  static void _collectMetrics(Map<String, dynamic> c, Set<String> out) {
    for (final k in ['all', 'any']) {
      if (c[k] is List) {
        for (final x in c[k] as List) {
          _collectMetrics(Map<String, dynamic>.from(x as Map), out);
        }
      }
    }
    if (c['not'] is Map) {
      _collectMetrics(Map<String, dynamic>.from(c['not'] as Map), out);
    }
    if (c['metric'] is String) out.add(c['metric'] as String);
  }

  /// Run all enabled rules. Confidence = base × fraction of evidence present.
  List<Recommendation> run(Map<String, dynamic> metrics) {
    final out = <Recommendation>[];
    for (final r in rules) {
      if (r['enabled'] == false) continue;
      final when = Map<String, dynamic>.from(r['when'] as Map);
      if (!evalCond(when, metrics)) continue;
      final used = <String>{};
      _collectMetrics(when, used);
      for (final x in (r['evidence'] as List? ?? const [])) {
        used.add(x as String);
      }
      final evidence = <String, dynamic>{};
      final missing = <String>[];
      for (final k in used) {
        if (metrics[k] != null) {
          evidence[k] = metrics[k];
        } else {
          missing.add(k);
        }
      }
      final base = (r['confidence_base'] as num? ?? 0.6).toDouble();
      final completeness = used.isEmpty ? 1.0 : evidence.length / used.length;
      final conf = ((base * completeness) * 100).roundToDouble() / 100;
      out.add(Recommendation(
        ruleId: r['id'] as String,
        action: r['action'] as String,
        textAr: r['text_ar'] as String,
        textEn: r['text_en'] as String,
        priority: (r['priority'] as num? ?? 1).toInt(),
        confidence: conf,
        evidence: evidence,
        missing: missing..sort(),
      ));
    }
    out.sort((a, b) {
      final p = b.priority.compareTo(a.priority);
      return p != 0 ? p : a.ruleId.compareTo(b.ruleId);
    });
    return out;
  }
}
