import 'package:flutter/widgets.dart';

/// Bilingual helper: every UI string is written in both languages inline,
/// which keeps Arabic (RTL) and English (LTR) in sync by construction.
bool isAr(BuildContext c) => Localizations.localeOf(c).languageCode == 'ar';
String t(BuildContext c, String ar, String en) => isAr(c) ? ar : en;

String goalLabel(BuildContext c, String g) {
  const m = {
    'loseWeight': ['تخفيف الوزن', 'Weight loss'],
    'burnFat': ['حرق الدهون', 'Fat loss'],
    'buildMuscle': ['بناء العضلات', 'Build muscle'],
    'strength': ['تقوية العضلات', 'Strength'],
    'gainMass': ['زيادة الكتلة العضلية', 'Gain muscle mass'],
    'toning': ['شد الجسم', 'Toning'],
    'fitness': ['تحسين اللياقة البدنية', 'General fitness'],
    'muscularEndurance': ['التحمل العضلي', 'Muscular endurance'],
    'cardioEndurance': ['التحمل القلبي التنفسي', 'Cardio endurance'],
    'flexibility': ['تحسين المرونة', 'Flexibility'],
    'balance': ['التوازن والتناسق الحركي', 'Balance & coordination'],
    'posture': ['تحسين القوام', 'Posture'],
    'maintain': ['المحافظة على الوزن', 'Maintain weight'],
    'performance': ['تحسين الأداء الرياضي', 'Sports performance'],
    'rehab': ['التأهيل الحركي (بإشراف مختص)', 'Rehabilitation (supervised)'],
    'seniorFunction': ['القدرات الوظيفية لكبار السن', 'Older-adult function'],
    'injuryPrevention': ['الوقاية من الإصابات', 'Injury prevention'],
  };
  final v = m[g];
  if (v == null) return g;
  return isAr(c) ? v[0] : v[1];
}

String faultText(BuildContext c, Map<String, dynamic> poseRules, String code) {
  final ft = (poseRules['fault_text'] as Map?)?[code] as Map?;
  if (ft == null) return code;
  return (isAr(c) ? ft['ar'] : ft['en']) as String;
}

const equipmentOptions = {
  'none': ['بدون معدات (وزن الجسم)', 'None (bodyweight)'],
  'chair': ['كرسي ثابت', 'Stable chair'],
  'wall': ['جدار', 'Wall'],
  'water_bottles': ['عبوات مياه', 'Water bottles'],
  'band': ['مطاط مقاوم', 'Resistance band'],
  'dumbbell': ['دمبل', 'Dumbbells'],
  'kettlebell': ['كيتل بل', 'Kettlebell'],
  'barbell': ['بار', 'Barbell'],
  'bench': ['مقعد', 'Bench'],
  'machine': ['أجهزة النادي', 'Gym machines'],
  'pullup_bar': ['بار عقلة', 'Pull-up bar'],
  'step': ['درجة/عتبة ثابتة', 'Stable step'],
  'ball': ['كرة إسفنجية', 'Soft ball'],
  'bike': ['دراجة', 'Bicycle'],
};

const restrictionOptions = {
  'knee_injury_acute': ['إصابة ركبة حالية', 'Current knee injury'],
  'shoulder_injury_acute': ['إصابة كتف حالية', 'Current shoulder injury'],
  'shoulder_impingement': ['انحشار الكتف', 'Shoulder impingement'],
  'low_back_pain_acute': ['ألم أسفل ظهر حاد', 'Acute low-back pain'],
  'wrist_injury': ['إصابة رسغ', 'Wrist injury'],
  'neck_injury_acute': ['إصابة رقبة', 'Neck injury'],
  'achilles_injury': ['إصابة وتر أخيل', 'Achilles injury'],
  'groin_injury': ['إصابة الأربية', 'Groin injury'],
  'hypertension_uncontrolled': ['ضغط دم غير منضبط', 'Uncontrolled blood pressure'],
  'cardiovascular': ['مرض قلبي وعائي', 'Cardiovascular disease'],
  'pregnancy': ['حمل', 'Pregnancy'],
  'pregnancy_late': ['حمل متقدم', 'Late pregnancy'],
  'osteoporosis': ['هشاشة العظام', 'Osteoporosis'],
  'glaucoma': ['الجلوكوما', 'Glaucoma'],
  'balance_impairment': ['ضعف التوازن', 'Balance impairment'],
  'balance_impairment_severe': ['ضعف توازن شديد', 'Severe balance impairment'],
};

String opt(BuildContext c, Map<String, List<String>> m, String k) =>
    m[k] == null ? k : (isAr(c) ? m[k]![0] : m[k]![1]);
