// AME Rehabilitation Engine — patient case files and specialist-governed
// protocols. The engine never activates a protocol on its own: assignment of
// any protocol requires a specialist role, and "high" risk protocols also
// require an explicit specialist approval recorded on the protocol.
import 'admin_engine.dart';
import 'safety_engine.dart';

/// Rehab domains supported by the case editor (spec §13).
const rehabDomains = [
  'Range of Motion', 'Muscle Strengthening', 'Grip Strength Training', 'Fine Motor Training',
  'Gross Motor Training', 'Functional Activities', 'Balance Training', 'Coordination Training',
  'Endurance Training', 'Postural Training', 'Activities of Daily Living', 'Functional Rehabilitation',
];

const rehabCategories = {
  'sports_injury': ['إصابات رياضية', 'Sports injury'],
  'limb_injury': ['إصابات الأطراف', 'Limb injury'],
  'muscle_weakness': ['ضعف العضلات', 'Muscle weakness'],
  'neuro': ['حالات عصبية', 'Neurological'],
  'elderly': ['كبار السن', 'Older adults'],
  'post_surgery': ['ما بعد الجراحة', 'Post-surgery'],
};

bool isSpecialist(Role r) =>
    r == Role.physiotherapist || r == Role.occupationalTherapist;

class RehabDecision {
  final bool allowed;
  final String code; // ok | not_specialist | needs_approval | no_consent | ai_forbidden
  const RehabDecision(this.allowed, this.code);
}

class RehabEngine {
  /// Can [actorRole] assign [protocol] to a patient?
  /// [byAi] is true when the request originates from the AI layer — always denied.
  static RehabDecision canAssign({
    required Role actorRole,
    required Map<String, dynamic> protocol,
    required bool hasConsent,
    bool byAi = false,
  }) {
    if (byAi) return const RehabDecision(false, 'ai_forbidden');
    if (!isSpecialist(actorRole)) return const RehabDecision(false, 'not_specialist');
    if (!hasConsent) return const RehabDecision(false, 'no_consent');
    final risk = protocol['risk_level'] as String? ?? 'moderate';
    final approvedBy = protocol['approved_by'] as String?;
    if (!SafetyEngine.rehabProtocolUsable(risk, approvedBy)) {
      return const RehabDecision(false, 'needs_approval');
    }
    return const RehabDecision(true, 'ok');
  }

  /// Approve a protocol (specialist only). Returns a new map.
  static Map<String, dynamic> approve(Map<String, dynamic> protocol, Role actorRole, String actor) {
    if (!Rbac.can(actorRole, Perm.approveRehabProtocol)) {
      throw StateError('not_allowed');
    }
    return {
      ...protocol,
      'status': 'approved',
      'approved_by': actor,
      'approved_at': DateTime.now().toIso8601String(),
    };
  }

  /// New empty case file.
  static Map<String, dynamic> newCase({
    required String patientName,
    required String category,
    String history = '',
  }) =>
      {
        'patient_name': patientName,
        'category': category,
        'history': history,
        'initial_assessment': '',
        'functional_problems': <String>[],
        'goals_short': <Map<String, dynamic>>[],
        'goals_long': <Map<String, dynamic>>[],
        'protocol_id': null,
        'plan_notes': '',
        'home_exercises': <Map<String, dynamic>>[],
        'sessions_planned': 8,
        'sessions': <Map<String, dynamic>>[],
        'status': 'active',
      };

  /// Session record: pain 0..10, scores per goal (0..100 attainment), notes.
  static Map<String, dynamic> addSession(Map<String, dynamic> c, {
    required DateTime date,
    required int pain,
    required Map<String, double> goalScores,
    String notes = '',
    List<String> exercisesDone = const [],
  }) {
    final sessions = [...((c['sessions'] as List?) ?? const [])];
    sessions.add({
      'date': date.toIso8601String(),
      'pain': pain,
      'goal_scores': goalScores,
      'notes': notes,
      'exercises': exercisesDone,
      'stop_flag': SafetyEngine.evaluatePain(pain).level == SafetyLevel.stop,
    });
    return {...c, 'sessions': sessions};
  }

  /// Progress summary: sessions done/planned, average goal attainment in the
  /// latest session, change vs first session, pain trend.
  static Map<String, dynamic> progress(Map<String, dynamic> c) {
    final s = ((c['sessions'] as List?) ?? const []).cast<Map>();
    final planned = (c['sessions_planned'] as num?)?.toInt() ?? 0;
    double? avg(Map m) {
      final g = Map<String, dynamic>.from(m['goal_scores'] as Map? ?? {});
      if (g.isEmpty) return null;
      return g.values.map((v) => (v as num).toDouble()).reduce((a, b) => a + b) / g.length;
    }

    final first = s.isEmpty ? null : avg(s.first);
    final last = s.isEmpty ? null : avg(s.last);
    double r1(double v) => (v * 10).roundToDouble() / 10;
    return {
      'sessions_done': s.length,
      'sessions_planned': planned,
      'completion_pct': planned == 0 ? null : r1(s.length / planned * 100),
      'goal_attainment_latest': last == null ? null : r1(last),
      'goal_attainment_change': (first == null || last == null) ? null : r1(last - first),
      'pain_first': s.isEmpty ? null : s.first['pain'],
      'pain_latest': s.isEmpty ? null : s.last['pain'],
      'stop_flags': s.where((x) => x['stop_flag'] == true).length,
    };
  }
}
