import 'package:flutter/material.dart';
import '../../core/app_state.dart';
import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../../engines/calc_engine.dart';
import '../widgets/common.dart';
import 'onboarding_screen.dart';
import 'progress_screen.dart';

const bmiCatLabels = {
  'underweight': ['نقص وزن', 'Underweight'],
  'normal': ['طبيعي', 'Normal'],
  'overweight': ['زيادة وزن', 'Overweight'],
  'obese_1': ['سمنة درجة 1', 'Obesity I'],
  'obese_2': ['سمنة درجة 2', 'Obesity II'],
  'obese_3': ['سمنة درجة 3', 'Obesity III'],
};

class BodyScreen extends StatelessWidget {
  const BodyScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = s.profile ?? {};
    return Scaffold(
      appBar: AppBar(title: Text(t(context, 'تحليل الجسم', 'Body analysis')), actions: [
        IconButton(
            icon: const Icon(Icons.edit),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const OnboardingScreen(editing: true)))),
      ]),
      body: FutureBuilder(
        future: Future.wait([s.targets(), s.db.records(s.uid, 'measure', limit: 1)]),
        builder: (c, snap) {
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final tg = snap.data![0] as Map<String, dynamic>?;
          final lastM = (snap.data![1] as List<Map<String, dynamic>>);
          final waist = lastM.isNotEmpty && lastM.first['waist_cm'] != null ? (lastM.first['waist_cm'] as num).toDouble() : (p['waist_cm'] as num?)?.toDouble();
          final h = s.height;
          final whtr = waist != null && h != null ? CalcEngine.waistToHeight(waist, h) : null;
          if (tg == null) {
            return emptyState(context, 'أكمل العمر والوزن والطول في الملف الشخصي.', 'Complete age, weight and height in your profile.');
          }
          final bfReliable = p['body_fat_reliable'] == true;
          return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: StatGrid(children: [
                StatTile(label: 'BMI', value: fmt(tg['bmi'], 1), sub: opt(context, bmiCatLabels, tg['bmi_cat'] as String)),
                StatTile(label: t(context, 'الخصر/الطول', 'Waist-to-height'), value: fmt(whtr, 2),
                    sub: whtr == null ? t(context, 'أدخل محيط الخصر', 'Enter waist') : (whtr >= 0.5 ? t(context, 'مرتفع (≥0.5)', 'Elevated (≥0.5)') : t(context, 'ضمن النطاق', 'Within range')),
                    color: whtr != null && whtr >= 0.5 ? AmeColors.amber : null),
                StatTile(label: 'BMR', value: fmt(tg['bmr']), sub: tg['bmr_formula'] as String?),
                StatTile(label: 'TDEE', value: fmt(tg['tdee']), sub: t(context, 'معامل النشاط', 'activity factor')),
                StatTile(label: t(context, 'نسبة الدهون', 'Body fat'), value: bfReliable ? '${p['body_fat_pct']}%' : '—',
                    sub: bfReliable ? t(context, 'قياس مدخل من المستخدم', 'user-entered measurement') : t(context, 'غير متوفر — لا تقدير وهمي', 'Not available — never faked')),
                StatTile(label: t(context, 'الكتلة العضلية', 'Muscle mass'), value: p['muscle_mass_reliable'] == true ? '${p['muscle_mass_kg']} kg' : '—',
                    sub: t(context, 'فقط من جهاز قياس موثوق', 'Only from a reliable device')),
                StatTile(label: t(context, 'السوائل التقديرية', 'Fluids estimate'), value: '${fmt(tg['fluids_ml'])} ml', color: AmeColors.amber),
                StatTile(label: t(context, 'الوزن المستهدف', 'Target weight'), value: '${fmt(p['target_weight_kg'] as num?, 1)} kg'),
              ]),
            ),
            SectionCard(
              title: t(context, 'كيف حُسبت هذه القيم؟', 'How were these calculated?'),
              icon: Icons.functions,
              child: Text(t(context,
                  'BMI = الوزن ÷ مربع الطول. BMR بمعادلة ${tg['bmr_formula']}. TDEE = BMR × معامل النشاط. السوائل = 35 مل/كغ + 500 مل لكل ساعة تمرين. هذه تقديرات للتخطيط الرياضي وليست قياسات سريرية.',
                  'BMI = weight ÷ height². BMR via ${tg['bmr_formula']}. TDEE = BMR × activity factor. Fluids = 35 ml/kg + 500 ml per training hour. Estimates for training planning — not clinical measurements.')),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: OutlinedButton.icon(
                icon: const Icon(Icons.insights),
                label: Text(t(context, 'متابعة القياسات', 'Track measurements')),
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ProgressScreen())),
              ),
            ),
          ]);
        },
      ),
    );
  }
}
