import 'package:flutter/material.dart';
import '../../core/app_state.dart';
import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../../engines/admin_engine.dart';
import '../../engines/inference_engine.dart';
import '../../engines/safety_engine.dart';
import '../widgets/common.dart';
import 'activity_screen.dart';
import 'admin_screens.dart';
import 'body_screen.dart';
import 'camera_coach_screen.dart';
import 'coach_hub_screen.dart';
import 'directory_screen.dart';
import 'library_screens.dart';
import 'muscle_map_screen.dart';
import 'nutrition_screens.dart';
import 'ramadan_screen.dart';
import 'plan_screen.dart';
import 'posture_screen.dart';
import 'progress_screen.dart';
import 'recovery_screen.dart';
import 'rehab_screens.dart';
import 'reminders_screen.dart';
import 'safety_screen.dart';
import 'settings_screen.dart';
import 'tests_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  Future<List<Recommendation>>? recs;
  Future<Map<String, dynamic>?>? targets;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = AppScope.of(context);
    recs = s.recommendations();
    targets = s.targets();
  }

  void go(Widget w) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => w)).then((_) {
        if (mounted) setState(() => didChangeDependencies());
      });

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final m = s.modules;
    final tiles = <(IconData, String, String, Widget, bool)>[
      (Icons.psychology, 'المدرب الذكي', 'Smart coach', const SmartCoachScreen(), true),
      (Icons.videocam, 'بدء التمرين', 'Start workout', const CameraExercisePicker(), m['camera_coach'] == true),
      (Icons.today, 'خطة اليوم', "Today's plan", const PlanScreen(), true),
      (Icons.accessibility_new, 'تحليل الجسم', 'Body analysis', const BodyScreen(), true),
      (Icons.person_search, 'خريطة العضلات', 'Muscle map', const MuscleMapScreen(), true),
      (Icons.restaurant, 'التغذية', 'Nutrition', const NutritionScreen(), m['nutrition'] == true),
      (Icons.nightlight_round, 'رمضان', 'Ramadan', const RamadanScreen(), m['ramadan'] == true),
      (Icons.trending_down, 'تخفيف الوزن', 'Weight loss', const GoalFocusScreen(focus: 'loss'), true),
      (Icons.fitness_center, 'بناء العضلات', 'Build muscle', const GoalFocusScreen(focus: 'muscle'), true),
      (Icons.healing, 'التأهيل الحركي', 'Rehabilitation', const RehabScreen(), m['rehab'] == true),
      (Icons.straighten, 'تقييم القوام', 'Posture', const PostureScreen(), m['posture'] == true),
      (Icons.bedtime, 'النوم والاستشفاء', 'Sleep & recovery', const RecoveryScreen(), true),
      (Icons.assessment, 'الاختبارات البدنية', 'Fitness tests', const TestsScreen(), true),
      (Icons.directions_walk, 'النشاط والمستشعرات', 'Activity & sensors', const ActivityScreen(), m['sensors'] == true),
      (Icons.insights, 'التقارير', 'Reports', const ProgressScreen(), m['reports'] == true),
      (Icons.menu_book, 'المكتبة الرياضية', 'Exercise library', const LibraryScreen(), true),
      (Icons.health_and_safety, 'السلامة والألم', 'Safety & pain', const SafetyScreen(), true),
      (Icons.alarm, 'التنبيهات', 'Reminders', const RemindersScreen(), true),
      (Icons.contacts, 'الاتصال بالمختصين', 'Specialists', const DirectoryScreen(), m['directory'] == true),
      (Icons.settings, 'الإعدادات', 'Settings', const SettingsScreen(), true),
      if (s.can(Perm.viewAudit) || s.can(Perm.manageUsers))
        (Icons.admin_panel_settings, 'لوحة التحكم', 'Admin panel', const AdminScreen(), true),
      if (s.can(Perm.viewAssignedClients))
        (Icons.groups, 'العملاء المفوضون', 'Assigned clients', const ClientsScreen(), true),
    ].where((x) => x.$5).toList();

    final needsClearance = s.screeningLevel == SafetyLevel.needsClearance;
    return Scaffold(
      appBar: AppBar(
        title: const Text('AME Smart Fitness AI'),
        actions: [
          IconButton(
            tooltip: t(context, 'توقف طارئ / أعراض', 'Emergency / symptoms'),
            icon: const Icon(Icons.emergency, color: AmeColors.red),
            onPressed: () => showSymptomCheck(context),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async => setState(() => didChangeDependencies()),
        child: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
            child: Text('${t(context, 'مرحباً', 'Hello')} ${s.profile?['name'] ?? s.user?['name'] ?? ''} — ${goalLabel(context, s.goal.name)}',
                style: Theme.of(context).textTheme.titleMedium),
          ),
          if (needsClearance)
            const Disclaimer(
                ar: 'التقييم الأولي أظهر عوامل خطورة. يرجى الحصول على موافقة الطبيب قبل التدريب. يمكنك تحديث التقييم من الإعدادات بعد الموافقة.',
                en: 'Screening found risk factors. Get medical clearance before training; update the screening in Settings afterwards.'),
          FutureBuilder<Map<String, dynamic>?>(
            future: targets,
            builder: (c, snap) {
              final tg = snap.data;
              if (tg == null) return const SizedBox();
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                child: StatGrid(children: [
                  StatTile(label: t(context, 'السعرات المستهدفة', 'Target kcal'), value: fmt(tg['kcal']), sub: t(context, 'تقديري', 'estimate')),
                  StatTile(label: t(context, 'البروتين', 'Protein'), value: '${fmt(tg['protein'])} g'),
                  StatTile(label: 'BMI', value: fmt(tg['bmi'], 1), sub: tg['bmi_cat'] as String?),
                  StatTile(label: 'TDEE', value: fmt(tg['tdee']), sub: tg['bmr_formula'] as String?, color: AmeColors.amber),
                ]),
              );
            },
          ),
          FutureBuilder<List<Recommendation>>(
            future: recs,
            builder: (c, snap) {
              final r = snap.data ?? [];
              if (r.isEmpty) return const SizedBox();
              final top = r.first;
              return Card(
                child: ListTile(
                  leading: const Icon(Icons.lightbulb, color: AmeColors.amber),
                  title: Text(t(context, top.textAr, top.textEn)),
                  subtitle: Text('${t(context, 'الثقة', 'Confidence')}: ${(top.confidence * 100).round()}% • ${r.length} ${t(context, 'توصيات', 'recommendations')}'),
                  onTap: () => go(const SmartCoachScreen()),
                ),
              );
            },
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: LayoutBuilder(builder: (c, box) {
              final cols = box.maxWidth > 700 ? 5 : (box.maxWidth > 480 ? 4 : 3);
              return GridView.count(
                crossAxisCount: cols,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 0.95,
                children: [
                  for (final x in tiles)
                    Semantics(
                      button: true,
                      label: t(context, x.$2, x.$3),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(18),
                        onTap: () => go(x.$4),
                        child: Ink(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(18),
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: Theme.of(context).brightness == Brightness.dark
                                  ? [AmeColors.navy2, AmeColors.navy]
                                  : [Colors.white, const Color(0xFFE6EEF6)],
                            ),
                            border: Border.all(color: AmeColors.green.withValues(alpha: 0.25)),
                          ),
                          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                            Icon(x.$1, size: 30, color: AmeColors.green),
                            const SizedBox(height: 6),
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 4),
                              child: Text(t(context, x.$2, x.$3),
                                  textAlign: TextAlign.center, maxLines: 2, style: const TextStyle(fontSize: 12)),
                            ),
                          ]),
                        ),
                      ),
                    ),
                ],
              );
            }),
          ),
        ]),
      ),
    );
  }
}
