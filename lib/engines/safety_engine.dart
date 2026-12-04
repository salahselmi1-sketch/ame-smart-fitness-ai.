// AME Safety Engine — screening, red flags, pain handling, contraindications.
// Pre-participation questions are paraphrased from the principles of the
// ACSM pre-participation screening algorithm (Riebe et al., 2015) and PAR-Q+;
// they are NOT a reproduction of the official PAR-Q+ form.

enum SafetyLevel { ok, caution, needsClearance, stop, emergency }

class SafetyDecision {
  final SafetyLevel level;
  final List<String> reasons; // machine codes
  final String messageAr;
  final String messageEn;
  const SafetyDecision(this.level, this.reasons, this.messageAr, this.messageEn);
  bool get allowsTraining =>
      level == SafetyLevel.ok || level == SafetyLevel.caution;
}

/// Symptoms that must stop training immediately and trigger urgent care advice.
const Set<String> emergencySymptoms = {
  'chest_pain',
  'fainting',
  'severe_breathlessness',
  'sudden_neuro', // sudden weakness, numbness, speech/vision loss, facial droop
  'irregular_heartbeat_with_dizziness',
};

/// Screening questions (keys) — each `true` answer is a flag.
const List<String> screeningKeys = [
  'heart_condition', // diagnosed heart disease / told to exercise only under supervision
  'chest_pain_activity', // chest pain at rest or during activity
  'dizziness_loss_balance', // dizziness or loss of consciousness in last 12 months
  'other_chronic', // other chronic condition (diabetes, kidney, lung, cancer...)
  'medication_chronic', // prescribed medication for a chronic condition
  'bone_joint_problem', // bone/joint/soft tissue problem worsened by activity
  'supervised_only', // doctor said activity only under medical supervision
  'pregnant',
  'uncontrolled_bp', // known uncontrolled high blood pressure
  'recent_surgery', // surgery in last 3 months
];

class SafetyEngine {
  /// Pre-participation screening.
  static SafetyDecision screen(Map<String, bool> answers, {int age = 30}) {
    final flags = screeningKeys.where((k) => answers[k] == true).toList();
    const hard = {
      'heart_condition',
      'chest_pain_activity',
      'dizziness_loss_balance',
      'supervised_only',
      'uncontrolled_bp',
      'recent_surgery',
    };
    if (flags.any(hard.contains)) {
      return SafetyDecision(
        SafetyLevel.needsClearance,
        flags,
        'توجد عوامل خطورة تستدعي مراجعة الطبيب أو المختص قبل بدء البرنامج. يمكنك استخدام الأقسام التعليمية فقط حتى الحصول على الموافقة.',
        'Risk factors found. Please obtain clearance from a physician/specialist before starting. Educational sections remain available.',
      );
    }
    if (flags.isNotEmpty || age >= 65) {
      return SafetyDecision(
        SafetyLevel.caution,
        [...flags, if (age >= 65) 'age_65_plus'],
        'يمكنك البدء بشدة خفيفة إلى متوسطة مع التدرج، ويُنصح باستشارة المختص.',
        'You may start at light-to-moderate intensity and progress gradually; consulting a specialist is advised.',
      );
    }
    return const SafetyDecision(SafetyLevel.ok, [], 'لا توجد عوامل خطورة مسجلة.',
        'No recorded risk factors.');
  }

  /// Evaluate symptoms reported during/after a session.
  static SafetyDecision evaluateSymptoms(Set<String> symptoms) {
    final em = symptoms.where(emergencySymptoms.contains).toList();
    if (em.isNotEmpty) {
      return SafetyDecision(
        SafetyLevel.emergency,
        em,
        'أوقف التمرين فوراً. هذه أعراض قد تكون خطيرة: اطلب المساعدة الطبية العاجلة الآن (اتصل بالطوارئ).',
        'Stop exercising now. These symptoms may be serious: seek emergency medical help immediately.',
      );
    }
    return const SafetyDecision(SafetyLevel.ok, [], '', '');
  }

  /// Pain rule (0–10 NRS). Sharp/radiating/joint-locking pain stops the exercise.
  static SafetyDecision evaluatePain(int intensity,
      {String type = 'dull', bool duringExercise = true}) {
    const stopTypes = {'sharp', 'radiating', 'locking', 'swelling', 'numbness'};
    if (intensity >= 7 || stopTypes.contains(type)) {
      return SafetyDecision(
        SafetyLevel.stop,
        ['pain_${intensity}_$type'],
        'أوقف هذا التمرين. يُنصح بمراجعة المختص قبل العودة إليه، وسيتم استبعاده من خطتك مؤقتاً.',
        'Stop this exercise. See a specialist before resuming; it will be removed from your plan for now.',
      );
    }
    if (intensity >= 4) {
      return SafetyDecision(
        SafetyLevel.caution,
        ['pain_moderate_$intensity'],
        'خفّف الحمل أو المدى الحركي أو اختر بديلاً. إذا استمر الألم أو زاد فأوقف التمرين.',
        'Reduce load or range, or choose an alternative. Stop if pain persists or increases.',
      );
    }
    return const SafetyDecision(SafetyLevel.ok, [], '', '');
  }

  /// Whether HIIT may be offered.
  static bool hiitAllowed({
    required SafetyLevel screening,
    required String level,
    required int age,
    required Set<String> conditions,
  }) {
    if (screening != SafetyLevel.ok) return false;
    if (level == 'beginner') return false;
    if (age >= 60) return false;
    const block = {'cardiovascular', 'hypertension', 'pregnancy', 'diabetes_uncontrolled'};
    return conditions.intersection(block).isEmpty;
  }

  /// Exercise is excluded if any of its contraindication tags matches the
  /// user's restrictions (injured regions, conditions, pain-flagged exercises).
  static bool exerciseAllowed(
      List<String> contraindications, Set<String> userRestrictions) {
    return contraindications.toSet().intersection(userRestrictions).isEmpty;
  }

  /// Rehab protocols of risk level "high" require specialist approval.
  static bool rehabProtocolUsable(String riskLevel, String? approvedBy) {
    if (riskLevel == 'high') return approvedBy != null && approvedBy.isNotEmpty;
    return true;
  }
}
