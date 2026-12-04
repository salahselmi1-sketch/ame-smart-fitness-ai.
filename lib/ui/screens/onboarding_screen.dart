import 'package:flutter/material.dart';
import '../../core/app_state.dart';
import '../../core/i18n.dart';
import '../../engines/calc_engine.dart';
import '../../engines/safety_engine.dart';
import '../widgets/common.dart';

const screeningText = {
  'heart_condition': ['هل شُخّصت بمرض في القلب أو طُلب منك ممارسة النشاط تحت إشراف طبي فقط؟', 'Diagnosed heart condition, or told to exercise only under medical supervision?'],
  'chest_pain_activity': ['هل تشعر بألم في الصدر أثناء الراحة أو النشاط؟', 'Chest pain at rest or during activity?'],
  'dizziness_loss_balance': ['هل فقدت توازنك بسبب الدوار أو فقدت الوعي خلال آخر 12 شهراً؟', 'Lost balance from dizziness or lost consciousness in the last 12 months?'],
  'other_chronic': ['هل لديك مرض مزمن آخر (سكري، كلى، رئة، سرطان...)؟', 'Another chronic condition (diabetes, kidney, lung, cancer...)?'],
  'medication_chronic': ['هل تتناول أدوية موصوفة لحالة مزمنة؟', 'Taking prescribed medication for a chronic condition?'],
  'bone_joint_problem': ['هل لديك مشكلة في العظام أو المفاصل أو الأنسجة تزداد مع النشاط؟', 'Bone/joint/soft-tissue problem made worse by activity?'],
  'supervised_only': ['هل أخبرك الطبيب أن تمارس النشاط تحت إشراف طبي فقط؟', 'Has a doctor said to be active only under medical supervision?'],
  'pregnant': ['هل أنتِ حامل حالياً؟', 'Currently pregnant?'],
  'uncontrolled_bp': ['هل لديك ارتفاع ضغط دم غير منضبط؟', 'Uncontrolled high blood pressure?'],
  'recent_surgery': ['هل أجريت عملية جراحية خلال آخر 3 أشهر؟', 'Surgery in the last 3 months?'],
};

class OnboardingScreen extends StatefulWidget {
  final bool editing;
  const OnboardingScreen({super.key, this.editing = false});
  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final c = <String, TextEditingController>{};
  Map<String, dynamic> p = {};
  int step = 0;
  final screening = <String, bool>{};

  TextEditingController ctl(String k) => c.putIfAbsent(k, () => TextEditingController(text: p[k]?.toString() ?? ''));

  @override
  void initState() {
    super.initState();
    final s = AppScope.read(context);
    p = Map<String, dynamic>.from(s.profile ?? {'name': s.user?['name'], 'sex': 'male', 'activity_level': 'light',
      'fitness_level': 'beginner', 'experience': 'none', 'goal': 'fitness', 'days_per_week': 3,
      'minutes_per_session': 40, 'equipment': ['none'], 'restrictions': <String>[], 'conditions': <String>[], 'allergies': <String>[], 'body_fat_reliable': false});
    final sc = p['screening'] as Map?;
    if (sc != null) screening.addAll(Map<String, bool>.from(sc));
  }

  void _collect() {
    for (final e in c.entries) {
      final v = e.value.text.trim();
      if (v.isEmpty) {
        p.remove(e.key);
        continue;
      }
      final n = double.tryParse(v.replaceAll(',', '.'));
      p[e.key] = (n != null && !['name', 'job', 'diet', 'injuries', 'surgeries', 'medications', 'chronic'].contains(e.key)) ? n : v;
    }
    if (p['age'] is double) p['age'] = (p['age'] as double).round();
  }

  Widget _chips(String key, Map<String, List<String>> options, {bool multi = true}) {
    final sel = multi ? ((p[key] as List?) ?? []).cast<String>().toSet() : {p[key] as String?};
    return Wrap(spacing: 6, runSpacing: 6, children: [
      for (final k in options.keys)
        FilterChip(
          label: Text(opt(context, options, k)),
          selected: sel.contains(k),
          onSelected: (v) => setState(() {
            if (multi) {
              final l = ((p[key] as List?) ?? []).cast<String>().toSet();
              v ? l.add(k) : l.remove(k);
              p[key] = l.toList();
            } else {
              p[key] = k;
            }
          }),
        ),
    ]);
  }

  List<Widget> _page(int i) {
    switch (i) {
      case 0:
        return [
          TextField(controller: ctl('name'), decoration: InputDecoration(labelText: t(context, 'الاسم', 'Name'))),
          NumField(t(context, 'العمر', 'Age'), ctl('age'), decimal: false),
          _chips('sex', {'male': ['ذكر', 'Male'], 'female': ['أنثى', 'Female']}, multi: false),
          NumField(t(context, 'الوزن', 'Weight'), ctl('weight_kg'), suffix: 'kg'),
          NumField(t(context, 'الطول', 'Height'), ctl('height_cm'), suffix: 'cm'),
          NumField(t(context, 'الوزن المستهدف', 'Target weight'), ctl('target_weight_kg'), suffix: 'kg'),
        ];
      case 1:
        return [
          Text(t(context, 'القياسات (اختيارية)', 'Measurements (optional)')),
          for (final k in ['waist_cm', 'abdomen_cm', 'chest_cm', 'arm_cm', 'thigh_cm', 'calf_cm'])
            NumField(_measureLabel(k), ctl(k), suffix: 'cm'),
          NumField(t(context, 'نسبة الدهون %', 'Body fat %'), ctl('body_fat_pct')),
          NumField(t(context, 'الكتلة العضلية', 'Muscle mass'), ctl('muscle_mass_kg'), suffix: 'kg'),
          SwitchListTile(
            value: p['body_fat_reliable'] == true,
            onChanged: (v) => setState(() => p['body_fat_reliable'] = v),
            title: Text(t(context, 'القياس من جهاز موثوق (DEXA/تحليل معتمد)', 'Measured by a reliable method (DEXA/validated device)')),
            subtitle: Text(t(context, 'لن يستخدم البرنامج النسبة في الحسابات إلا إذا كانت موثوقة', 'Only reliable values are used in calculations')),
          ),
        ];
      case 2:
        return [
          Text(t(context, 'الفحص الصحي قبل التمرين', 'Pre-exercise health screening'), style: Theme.of(context).textTheme.titleMedium),
          for (final k in screeningKeys)
            CheckboxListTile(
              value: screening[k] ?? false,
              onChanged: (v) => setState(() => screening[k] = v ?? false),
              title: Text(opt(context, screeningText, k)),
            ),
          TextField(controller: ctl('chronic'), decoration: InputDecoration(labelText: t(context, 'الأمراض المزمنة', 'Chronic conditions'))),
          TextField(controller: ctl('injuries'), decoration: InputDecoration(labelText: t(context, 'الإصابات السابقة والحالية', 'Past/current injuries'))),
          TextField(controller: ctl('surgeries'), decoration: InputDecoration(labelText: t(context, 'العمليات الجراحية', 'Surgeries'))),
          TextField(controller: ctl('medications'), decoration: InputDecoration(labelText: t(context, 'أدوية قد تؤثر على النشاط', 'Medications affecting activity'))),
          const SizedBox(height: 8),
          Text(t(context, 'القيود الحركية والطبية', 'Movement & medical restrictions')),
          _chips('restrictions', restrictionOptions),
        ];
      case 3:
        return [
          TextField(controller: ctl('job'), decoration: InputDecoration(labelText: t(context, 'طبيعة العمل', 'Occupation'))),
          Text(t(context, 'مستوى النشاط اليومي', 'Daily activity level')),
          _chips('activity_level', {
            'sedentary': ['خامل (عمل مكتبي)', 'Sedentary'],
            'light': ['خفيف (1–3 أيام)', 'Light (1–3 d/wk)'],
            'moderate': ['متوسط (3–5 أيام)', 'Moderate (3–5 d/wk)'],
            'very': ['مرتفع (6–7 أيام)', 'Very active'],
            'extreme': ['مرتفع جداً / عمل بدني', 'Extreme / physical job'],
          }, multi: false),
          NumField(t(context, 'ساعات النوم', 'Sleep hours'), ctl('sleep_h')),
          TextField(controller: ctl('diet'), decoration: InputDecoration(labelText: t(context, 'النظام الغذائي الحالي', 'Current diet'))),
          Text(t(context, 'الحساسية الغذائية', 'Food allergies')),
          _chips('allergies', {
            'gluten': ['جلوتين', 'Gluten'], 'dairy': ['ألبان', 'Dairy'], 'egg': ['بيض', 'Egg'],
            'nuts': ['مكسرات', 'Tree nuts'], 'peanut': ['فول سوداني', 'Peanut'], 'sesame': ['سمسم', 'Sesame'], 'fish': ['سمك', 'Fish'],
          }),
        ];
      case 4:
        return [
          Text(t(context, 'مستوى اللياقة', 'Fitness level')),
          _chips('fitness_level', {'beginner': ['مبتدئ', 'Beginner'], 'intermediate': ['متوسط', 'Intermediate'], 'advanced': ['متقدم', 'Advanced']}, multi: false),
          Text(t(context, 'الخبرة الرياضية', 'Training experience')),
          _chips('experience', {'none': ['لا يوجد', 'None'], 'lt1y': ['أقل من سنة', '< 1 year'], '1to3y': ['1–3 سنوات', '1–3 years'], 'gt3y': ['أكثر من 3 سنوات', '> 3 years']}, multi: false),
          Text(t(context, 'المعدات المتوفرة', 'Available equipment')),
          _chips('equipment', equipmentOptions),
          NumField(t(context, 'الوقت المتاح يومياً (دقيقة)', 'Minutes per session'), ctl('minutes_per_session'), decimal: false),
          NumField(t(context, 'أيام التدريب أسبوعياً', 'Training days per week'), ctl('days_per_week'), decimal: false),
        ];
      default:
        return [
          Text(t(context, 'الهدف الرياضي', 'Goal'), style: Theme.of(context).textTheme.titleMedium),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final g in Goal.values)
              ChoiceChip(label: Text(goalLabel(context, g.name)), selected: p['goal'] == g.name, onSelected: (_) => setState(() => p['goal'] = g.name)),
          ]),
          NumField(t(context, 'المدة المستهدفة (أسابيع)', 'Target duration (weeks)'), ctl('target_weeks'), decimal: false),
        ];
    }
  }

  String _measureLabel(String k) {
    const m = {
      'waist_cm': ['محيط الخصر', 'Waist'], 'abdomen_cm': ['محيط البطن', 'Abdomen'], 'chest_cm': ['محيط الصدر', 'Chest'],
      'arm_cm': ['محيط الذراع', 'Arm'], 'thigh_cm': ['محيط الفخذ', 'Thigh'], 'calf_cm': ['محيط الساق', 'Calf'],
    };
    return opt(context, m, k);
  }

  Future<void> _finish() async {
    _collect();
    final s = AppScope.read(context);
    if (p['age'] == null || p['weight_kg'] == null || p['height_cm'] == null) {
      toast(context, t(context, 'العمر والوزن والطول مطلوبة', 'Age, weight and height are required'));
      setState(() => step = 0);
      return;
    }
    final age = (p['age'] as num).toInt();
    final w = (p['weight_kg'] as num).toDouble(), h = (p['height_cm'] as num).toDouble();
    if (age < 13 || age > 100 || w < 25 || w > 300 || h < 110 || h > 230) {
      toast(context, t(context, 'القيم خارج النطاق المقبول', 'Values outside the accepted range'));
      setState(() => step = 0);
      return;
    }
    final decision = SafetyEngine.screen(screening, age: age);
    p['screening'] = screening;
    p['screening_level'] = decision.level.name;
    p['screening_reasons'] = decision.reasons;
    if (screening['pregnant'] == true) {
      final r = ((p['restrictions'] as List?) ?? []).cast<String>().toSet()..add('pregnancy');
      p['restrictions'] = r.toList();
    }
    if (screening['uncontrolled_bp'] == true) {
      final r = ((p['restrictions'] as List?) ?? []).cast<String>().toSet()..add('hypertension_uncontrolled');
      p['restrictions'] = r.toList();
    }
    if (screening['heart_condition'] == true) {
      final r = ((p['conditions'] as List?) ?? []).cast<String>().toSet()..add('cardiovascular');
      p['conditions'] = r.toList();
    }
    final first = s.profile == null;
    // Show the result BEFORE saving: saving re-routes the Gate to Home.
    await showDialog(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(t(d, 'نتيجة التقييم الأولي', 'Initial screening result')),
        content: Text(t(d, decision.messageAr, decision.messageEn)),
        actions: [FilledButton(onPressed: () => Navigator.pop(d), child: Text(t(d, 'متابعة', 'Continue')))],
      ),
    );
    s.profile = p;
    await s.db.saveProfile(s.uid, p);
    if (first) await s.db.addRecord(s.uid, 'weight', {'kg': w}, source: 'profile');
    await s.db.audit(s.actor, first ? 'profile_created' : 'profile_updated', 'profile');
    if (decision.allowsTraining) {
      await s.generatePlan();
    } else {
      s.refresh();
    }
    if (widget.editing && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final titles = [
      t(context, 'البيانات الأساسية', 'Basics'),
      t(context, 'القياسات', 'Measurements'),
      t(context, 'الصحة والسلامة', 'Health & safety'),
      t(context, 'نمط الحياة', 'Lifestyle'),
      t(context, 'التدريب', 'Training'),
      t(context, 'الهدف', 'Goal'),
    ];
    return Scaffold(
      appBar: AppBar(title: Text('${titles[step]} (${step + 1}/6)')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        LinearProgressIndicator(value: (step + 1) / 6),
        const SizedBox(height: 12),
        ..._page(step),
        const SizedBox(height: 18),
        Row(children: [
          if (step > 0)
            Expanded(child: OutlinedButton(onPressed: () => setState(() { _collect(); step--; }), child: Text(t(context, 'السابق', 'Back')))),
          if (step > 0) const SizedBox(width: 10),
          Expanded(
            child: FilledButton(
              onPressed: () {
                if (step < 5) {
                  _collect();
                  setState(() => step++);
                } else {
                  _finish();
                }
              },
              child: Text(step < 5 ? t(context, 'التالي', 'Next') : t(context, 'حفظ وإنشاء الخطة', 'Save & create plan')),
            ),
          ),
        ]),
        const Disclaimer(
            ar: 'المعلومات تُستخدم محلياً على جهازك ولا تُرسل لأي جهة دون موافقتك. التقييم لا يغني عن الاستشارة الطبية.',
            en: 'Data stays on your device unless you consent to sync. Screening does not replace medical advice.'),
      ]),
    );
  }
}
