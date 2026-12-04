import 'package:flutter/material.dart';
import '../../core/app_state.dart';
import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../widgets/common.dart';
import '../widgets/painters.dart';
import 'camera_coach_screen.dart';
import 'muscle_map_screen.dart';

const categoryLabels = {
  'strength': ['قوة ومقاومة', 'Strength / resistance'],
  'stretch': ['إطالة', 'Stretching'],
  'cardio': ['تحمل قلبي', 'Cardio'],
  'mobility': ['حركية ومدى', 'Mobility'],
  'functional': ['وظيفي', 'Functional'],
  'rehab': ['تأهيلي', 'Rehab'],
  'balance': ['توازن', 'Balance'],
};

const envLabels = {
  'home': ['المنزل', 'Home'],
  'gym': ['النادي', 'Gym'],
  'outdoor': ['الأماكن المفتوحة', 'Outdoors'],
  'work': ['مكان العمل', 'Workplace'],
  'small_space': ['مساحة صغيرة', 'Small space'],
  'limited': ['إمكانيات محدودة', 'Limited resources'],
};

const equipmentSafety = {
  'chair': ['استخدم كرسياً ثابتاً بلا عجلات ومستنداً إلى الجدار.', 'Use a stable chair without wheels, backed against a wall.'],
  'water_bottles': ['تأكد من إحكام الغطاء وجودة القبضة؛ لا تستخدمها فوق الرأس إن كانت زلقة.', 'Check caps are tight and grip is secure; avoid overhead use if slippery.'],
  'band': ['افحص المطاط من التشققات وثبّته بنقطة ارتكاز متينة.', 'Inspect bands for cracks and anchor to a solid point.'],
  'wall': ['تأكد من أن الأرضية غير زلقة.', 'Make sure the floor is not slippery.'],
  'step': ['يجب أن تكون الدرجة ثابتة وغير زلقة وبارتفاع مناسب.', 'The step must be stable, non-slip and of suitable height.'],
  'pullup_bar': ['تأكد من تثبيت البار وتحمّله لوزنك قبل الاستخدام.', 'Verify the bar is fixed and rated for your weight.'],
  'dumbbell': ['أحكم أقفال الأقراص قبل كل مجموعة.', 'Secure plate collars before each set.'],
  'barbell': ['استخدم مساند أمان أو مساعداً مع الأحمال الثقيلة.', 'Use safety pins or a spotter with heavy loads.'],
};

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});
  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  String q = '';
  String? cat, env, equip;
  int? level;
  bool mineOnly = false;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final myEq = ((s.profile?['equipment'] as List?) ?? const ['none']).cast<String>().toSet()..add('none');
    final list = s.exercises.where((e) {
      if (q.isNotEmpty) {
        final n = '${e['name_ar']} ${e['name_en']}'.toLowerCase();
        if (!n.contains(q.toLowerCase())) return false;
      }
      if (cat != null && e['category'] != cat) return false;
      if (env != null && !((e['environments'] as List?) ?? const []).contains(env)) return false;
      if (equip != null && !(e['equipment'] as List).contains(equip)) return false;
      if (level != null && e['level'] != level) return false;
      if (mineOnly && !(e['equipment'] as List).every((x) => myEq.contains(x))) return false;
      return true;
    }).toList();
    return Scaffold(
      appBar: AppBar(title: Text(t(context, 'المكتبة الرياضية', 'Exercise library')), actions: [
        IconButton(
            tooltip: t(context, 'خريطة العضلات', 'Muscle map'),
            icon: const Icon(Icons.person_search),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const MuscleMapScreen()))),
      ]),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: TextField(
            decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: t(context, 'بحث بالعربية أو الإنجليزية', 'Search (Arabic or English)')),
            onChanged: (v) => setState(() => q = v),
          ),
        ),
        SizedBox(
          height: 52,
          child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 8), children: [
            _drop(context, t(context, 'التصنيف', 'Category'), cat, categoryLabels, (v) => setState(() => cat = v)),
            _drop(context, t(context, 'المكان', 'Place'), env, envLabels, (v) => setState(() => env = v)),
            _drop(context, t(context, 'المعدات', 'Equipment'), equip, equipmentOptions, (v) => setState(() => equip = v)),
            _drop(context, t(context, 'المستوى', 'Level'), level?.toString(),
                {'1': ['مبتدئ', 'Beginner'], '2': ['متوسط', 'Intermediate'], '3': ['متقدم', 'Advanced']},
                (v) => setState(() => level = v == null ? null : int.parse(v))),
            Padding(
              padding: const EdgeInsets.all(4),
              child: FilterChip(
                  label: Text(t(context, 'بمعداتي فقط', 'My equipment only')),
                  selected: mineOnly,
                  onSelected: (v) => setState(() => mineOnly = v)),
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Align(alignment: AlignmentDirectional.centerStart, child: Text('${list.length} ${t(context, 'تمرين', 'exercises')}')),
        ),
        Expanded(
          child: ListView.builder(
            itemCount: list.length,
            itemBuilder: (c, i) {
              final e = list[i];
              final blocked = s.restrictions.intersection(((e['contraindications'] as List?) ?? const []).cast<String>().toSet()).isNotEmpty;
              return ListTile(
                leading: CircleAvatar(
                  backgroundColor: AmeColors.green.withValues(alpha: 0.15),
                  child: Icon(e['camera_rule'] != null ? Icons.videocam : Icons.fitness_center, color: AmeColors.green, size: 20),
                ),
                title: Text(isAr(context) ? e['name_ar'] as String : e['name_en'] as String),
                subtitle: Text('${opt(context, categoryLabels, e['category'] as String)} • ${t(context, 'مستوى', 'Level')} ${e['level']}'
                    '${blocked ? ' • ${t(context, 'غير مناسب لقيودك', 'Not suitable for your restrictions')}' : ''}'),
                trailing: blocked ? const Icon(Icons.block, color: AmeColors.red) : null,
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ExerciseDetailScreen(ex: e))),
              );
            },
          ),
        ),
      ]),
    );
  }

  Widget _drop(BuildContext c, String label, String? value, Map<String, List<String>> m, ValueChanged<String?> on) => Padding(
        padding: const EdgeInsets.all(4),
        child: PopupMenuButton<String?>(
          onSelected: on,
          itemBuilder: (_) => [
            PopupMenuItem(value: null, child: Text(t(c, 'الكل', 'All'))),
            for (final k in m.keys) PopupMenuItem(value: k, child: Text(opt(c, m, k))),
          ],
          child: Chip(label: Text(value == null ? label : opt(c, m, value)), avatar: const Icon(Icons.filter_list, size: 16)),
        ),
      );
}

class ExerciseDetailScreen extends StatelessWidget {
  final Map<String, dynamic> ex;
  const ExerciseDetailScreen({super.key, required this.ex});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final ar = isAr(context);
    List<String> l(String k) => ((ex[k] as List?) ?? const []).map((e) => '$e').toList();
    String muscleName(String id) {
      final m = s.muscles.where((x) => x['id'] == id);
      return m.isEmpty ? id : (ar ? m.first['name_ar'] : m.first['name_en']) as String;
    }

    final contra = l('contraindications');
    final blocked = s.restrictions.intersection(contra.toSet()).isNotEmpty;
    final kf = ((ex['keyframes'] as List?) ?? const []).cast<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    final rule = ex['camera_rule'] as String?;
    return Scaffold(
      appBar: AppBar(title: Text(ar ? ex['name_ar'] as String : ex['name_en'] as String)),
      body: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
        if (kf.isNotEmpty)
          Card(
            child: Column(children: [
              SizedBox(height: 220, child: StickFigure(keyframes: kf, rule: rule ?? (ex['pattern'] as String? ?? ''))),
              Padding(
                padding: const EdgeInsets.all(6),
                child: Text(t(context, 'رسم توضيحي متحرك مولَّد من زوايا مرجعية (ليس فيديو مسجلاً).', 'Illustrative animation generated from reference angles (not a recorded video).'),
                    style: Theme.of(context).textTheme.bodySmall),
              ),
            ]),
          ),
        if (blocked)
          Disclaimer(
              ar: 'هذا التمرين يتعارض مع قيودك المسجلة (${contra.where(s.restrictions.contains).map((r) => opt(context, restrictionOptions, r)).join('، ')}). استخدم أحد البدائل.',
              en: 'This exercise conflicts with your recorded restrictions. Use an alternative.'),
        SectionCard(
          title: t(context, 'معلومات أساسية', 'Basics'),
          icon: Icons.info,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${ex['name_ar']} — ${ex['name_en']}'),
            Text('${t(context, 'التصنيف', 'Category')}: ${opt(context, categoryLabels, ex['category'] as String)} • ${t(context, 'المستوى', 'Level')}: ${ex['level']}/3'),
            Text('${t(context, 'العضلات المستهدفة', 'Target muscles')}: ${l('primary').map(muscleName).join('، ')}'),
            Text('${t(context, 'العضلات المساعدة', 'Assisting muscles')}: ${l('secondary').map(muscleName).join('، ')}'),
            Text('${t(context, 'المعدات', 'Equipment')}: ${l('equipment').map((e) => opt(context, equipmentOptions, e)).join('، ')}'),
            Text('${t(context, 'الأماكن', 'Places')}: ${l('environments').map((e) => opt(context, envLabels, e)).join('، ')}'),
            Text('${t(context, 'الإيقاع', 'Tempo')}: ${ex['tempo'] ?? '—'} • MET ≈ ${ex['met'] ?? '—'}'),
          ]),
        ),
        SectionCard(
          title: t(context, 'طريقة الأداء', 'How to perform'),
          icon: Icons.list_alt,
          child: Column(children: [
            for (final (i, st) in l(ar ? 'steps_ar' : 'steps_en').indexed)
              ListTile(dense: true, leading: CircleAvatar(radius: 12, child: Text('${i + 1}', style: const TextStyle(fontSize: 11))), title: Text(st)),
          ]),
        ),
        if (l('phases_ar').isNotEmpty || (ex['ref_angles'] as Map?)?.isNotEmpty == true)
          SectionCard(
            title: t(context, 'مراحل الحركة والزوايا المرجعية', 'Movement phases & reference angles'),
            icon: Icons.architecture,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (final p in l('phases_ar')) Text('• $p'),
              for (final e in ((ex['ref_angles'] as Map?) ?? const {}).entries) Text('• ${e.key}: ${e.value}'),
            ]),
          ),
        SectionCard(
          title: t(context, 'الأخطاء الشائعة', 'Common mistakes'),
          icon: Icons.error_outline,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [for (final e in l('common_errors_ar')) Text('• $e')]),
        ),
        SectionCard(
          title: t(context, 'الاحتياطات وموانع الاستخدام', 'Precautions & contraindications'),
          icon: Icons.health_and_safety,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final e in l('precautions_ar')) Text('• $e'),
            if (contra.isNotEmpty) Text('${t(context, 'موانع', 'Contraindications')}: ${contra.map((r) => opt(context, restrictionOptions, r)).join('، ')}'),
            for (final eq in l('equipment'))
              if (equipmentSafety[eq] != null) Text('• ${opt(context, equipmentSafety, eq)}'),
          ]),
        ),
        if (rule != null)
          SectionCard(
            title: t(context, 'معايير التقييم بالكاميرا', 'Camera evaluation criteria'),
            icon: Icons.videocam,
            child: _CameraCriteria(rule: rule),
          ),
        SectionCard(
          title: t(context, 'البدائل', 'Alternatives'),
          icon: Icons.swap_horiz,
          child: Wrap(spacing: 6, runSpacing: 6, children: [
            for (final a in l('alternatives'))
              ActionChip(
                label: Text(s.exName(context, a)),
                onPressed: () {
                  final e = s.exercise(a);
                  if (e != null) Navigator.of(context).push(MaterialPageRoute(builder: (_) => ExerciseDetailScreen(ex: e)));
                },
              ),
          ]),
        ),
        SectionCard(
          title: t(context, 'المراجع العلمية', 'References'),
          icon: Icons.menu_book,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [for (final r in l('references')) Text('• $r', style: Theme.of(context).textTheme.bodySmall)]),
        ),
        if (rule != null && s.modules['camera_coach'] == true && !blocked)
          Padding(
            padding: const EdgeInsets.all(12),
            child: FilledButton.icon(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => CameraCoachScreen(ruleId: rule, exerciseId: ex['id'] as String, sets: 1, targetReps: 10))),
              icon: const Icon(Icons.videocam),
              label: Text(t(context, 'تجربة مع المدرب بالكاميرا', 'Try with the camera coach')),
            ),
          ),
      ]),
    );
  }
}

class _CameraCriteria extends StatelessWidget {
  final String rule;
  const _CameraCriteria({required this.rule});
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final r = (s.poseRules['rules'] as Map)[rule] as Map?;
    if (r == null) return const Text('—');
    final faults = ((r['faults'] as List?) ?? const []).cast<Map>();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(r['type'] == 'hold'
          ? '${t(context, 'ثبات', 'Hold')}: ${(r['joints'] as List).join('-')} ${t(context, 'ضمن', 'within')} ${r['hold_range']}°'
          : '${t(context, 'المفصل', 'Joint')}: ${(r['joints'] as List).join('-')} • ${t(context, 'البداية', 'start')} ${r['start']}° → ${t(context, 'الهدف', 'target')} ${r['target']}° • ${t(context, 'أقل مدة للتكرار', 'min rep time')} ${r['min_rep_s']}s'),
      for (final f in faults)
        Text('• ${faultText(context, s.poseRules, f['code'] as String)} (${f['severity'] == 'major' ? t(context, 'يوقف العد', 'pauses counting') : t(context, 'تنبيه', 'cue')})'),
    ]);
  }
}
