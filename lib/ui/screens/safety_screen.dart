import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/app_state.dart';
import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../../engines/safety_engine.dart';
import '../widgets/common.dart';

const symptomLabels = {
  'chest_pain': ['ألم أو ضغط في الصدر', 'Chest pain or pressure'],
  'fainting': ['إغماء أو شبه إغماء', 'Fainting or near-fainting'],
  'severe_breathlessness': ['ضيق تنفس شديد غير معتاد', 'Severe, unusual shortness of breath'],
  'sudden_neuro': ['أعراض عصبية مفاجئة (ضعف/تنميل/صعوبة كلام أو رؤية)', 'Sudden neurological symptoms (weakness, numbness, speech/vision)'],
  'irregular_heartbeat_with_dizziness': ['خفقان غير منتظم مع دوار', 'Irregular heartbeat with dizziness'],
  'dizziness': ['دوار خفيف', 'Mild dizziness'],
  'nausea': ['غثيان', 'Nausea'],
};

const painRegions = {
  'neck': ['الرقبة', 'Neck'], 'shoulder': ['الكتف', 'Shoulder'], 'elbow': ['المرفق', 'Elbow'],
  'wrist': ['الرسغ/اليد', 'Wrist/hand'], 'upper_back': ['أعلى الظهر', 'Upper back'],
  'low_back': ['أسفل الظهر', 'Lower back'], 'hip': ['الورك', 'Hip'], 'knee': ['الركبة', 'Knee'],
  'ankle': ['الكاحل/القدم', 'Ankle/foot'], 'chest': ['الصدر', 'Chest'], 'other': ['أخرى', 'Other'],
};

const painTypes = {
  'dull': ['ألم عضلي خفيف/متوقع', 'Dull / muscular'],
  'sharp': ['ألم حاد/طاعن', 'Sharp / stabbing'],
  'radiating': ['ألم ممتد/منتشر', 'Radiating'],
  'locking': ['انغلاق أو عدم ثبات المفصل', 'Joint locking / giving way'],
  'swelling': ['تورم', 'Swelling'],
  'numbness': ['تنميل', 'Numbness / tingling'],
};

/// Global emergency check, reachable from every screen's app bar.
Future<void> showSymptomCheck(BuildContext context) async {
  final sel = <String>{};
  final res = await showDialog<Set<String>>(
    context: context,
    builder: (d) => StatefulBuilder(
      builder: (d, set) => AlertDialog(
        title: Text(t(d, 'هل تشعر بأي من الأعراض التالية الآن؟', 'Do you have any of these symptoms now?')),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (final k in symptomLabels.keys)
              CheckboxListTile(
                dense: true,
                value: sel.contains(k),
                title: Text(opt(d, symptomLabels, k)),
                onChanged: (v) => set(() => v == true ? sel.add(k) : sel.remove(k)),
              ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: Text(t(d, 'إلغاء', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(d, sel), child: Text(t(d, 'تقييم', 'Check'))),
        ],
      ),
    ),
  );
  if (res == null || !context.mounted) return;
  final s = AppScope.read(context);
  final dec = SafetyEngine.evaluateSymptoms(res);
  if (res.isNotEmpty) await s.db.addRecord(s.uid, 'symptom', {'symptoms': res.toList(), 'level': dec.level.name});
  if (!context.mounted) return;
  if (dec.level == SafetyLevel.emergency) {
    await Navigator.of(context).push(MaterialPageRoute(fullscreenDialog: true, builder: (_) => EmergencyScreen(reasons: dec.reasons)));
  } else if (res.isNotEmpty) {
    await showDialog(
      context: context,
      builder: (d) => AlertDialog(
        content: Text(t(d, 'أوقف التمرين واسترح. إذا استمرت الأعراض أو ازدادت فاطلب المساعدة الطبية.',
            'Stop and rest. If symptoms persist or worsen, seek medical help.')),
        actions: [FilledButton(onPressed: () => Navigator.pop(d), child: const Text('OK'))],
      ),
    );
  }
}

class EmergencyScreen extends StatelessWidget {
  final List<String> reasons;
  const EmergencyScreen({super.key, required this.reasons});
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return Scaffold(
      backgroundColor: AmeColors.red,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Icon(Icons.emergency, size: 80, color: Colors.white),
            const SizedBox(height: 16),
            Text(t(context, 'أوقف التمرين فوراً', 'STOP EXERCISING NOW'),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            Text(
                t(context,
                    'الأعراض المسجلة قد تكون خطيرة. اطلب المساعدة الطبية العاجلة الآن، ولا تقد السيارة بنفسك. اجلس أو استلقِ واطلب من شخص قريب البقاء معك.',
                    'These symptoms may be serious. Seek emergency medical help now; do not drive yourself. Sit or lie down and ask someone to stay with you.'),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontSize: 17)),
            const SizedBox(height: 10),
            Text(reasons.map((r) => opt(context, symptomLabels, r)).join(' • '),
                textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
            const Spacer(),
            FutureBuilder<String?>(
              future: s.db.setting('emergency_number'),
              builder: (c, snap) {
                final n = snap.data ?? '101';
                return FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: AmeColors.red,
                      padding: const EdgeInsets.all(18)),
                  icon: const Icon(Icons.call),
                  label: Text('${t(context, 'اتصال بالطوارئ', 'Call emergency')} $n', style: const TextStyle(fontSize: 18)),
                  onPressed: () => launchUrl(Uri(scheme: 'tel', path: n)),
                );
              },
            ),
            const SizedBox(height: 8),
            Text(t(context, 'يمكن تعديل رقم الطوارئ من الإعدادات.', 'The emergency number can be changed in Settings.'),
                textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70, fontSize: 12)),
            const SizedBox(height: 12),
            OutlinedButton(
              style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Colors.white)),
              onPressed: () => Navigator.pop(context),
              child: Text(t(context, 'إغلاق', 'Close')),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Pain logging dialog shared by workout screens. Returns the decision.
Future<SafetyDecision?> logPain(BuildContext context, {String? exerciseId}) async {
  var intensity = 3.0;
  var region = 'knee';
  var type = 'dull';
  final note = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => StatefulBuilder(
      builder: (d, set) => AlertDialog(
        title: Text(t(d, 'تسجيل ألم', 'Log pain')),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${t(d, 'الشدة', 'Intensity')}: ${intensity.round()}/10'),
            Slider(value: intensity, min: 0, max: 10, divisions: 10, onChanged: (v) => set(() => intensity = v)),
            DropdownButtonFormField<String>(
              value: region,
              decoration: InputDecoration(labelText: t(d, 'الموقع', 'Location')),
              items: [for (final k in painRegions.keys) DropdownMenuItem(value: k, child: Text(opt(d, painRegions, k)))],
              onChanged: (v) => set(() => region = v!),
            ),
            DropdownButtonFormField<String>(
              value: type,
              decoration: InputDecoration(labelText: t(d, 'النوع', 'Type')),
              items: [for (final k in painTypes.keys) DropdownMenuItem(value: k, child: Text(opt(d, painTypes, k)))],
              onChanged: (v) => set(() => type = v!),
            ),
            TextField(controller: note, decoration: InputDecoration(labelText: t(d, 'ملاحظات', 'Notes'))),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(t(d, 'إلغاء', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(t(d, 'حفظ', 'Save'))),
        ],
      ),
    ),
  );
  if (ok != true || !context.mounted) return null;
  final s = AppScope.read(context);
  final dec = SafetyEngine.evaluatePain(intensity.round(), type: type);
  await s.db.addRecord(s.uid, 'pain', {
    'intensity': intensity.round(),
    'region': region,
    'type': type,
    'exercise_id': exerciseId,
    'note': note.text,
    'decision': dec.level.name,
  });
  await s.refreshPainExclusions();
  if (region == 'chest' && context.mounted) {
    await Navigator.of(context).push(MaterialPageRoute(
        fullscreenDialog: true, builder: (_) => const EmergencyScreen(reasons: ['chest_pain'])));
    return dec;
  }
  if (dec.level != SafetyLevel.ok && context.mounted) {
    await showDialog(
      context: context,
      builder: (d) => AlertDialog(
        icon: Icon(Icons.warning, color: dec.level == SafetyLevel.stop ? AmeColors.red : AmeColors.amber),
        content: Text(t(d, dec.messageAr, dec.messageEn)),
        actions: [FilledButton(onPressed: () => Navigator.pop(d), child: const Text('OK'))],
      ),
    );
  }
  return dec;
}

class SafetyScreen extends StatefulWidget {
  const SafetyScreen({super.key});
  @override
  State<SafetyScreen> createState() => _SafetyScreenState();
}

class _SafetyScreenState extends State<SafetyScreen> {
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = s.profile ?? {};
    return Scaffold(
      appBar: AppBar(title: Text(t(context, 'السلامة والإصابات', 'Safety & injuries'))),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          await logPain(context);
          setState(() {});
        },
        icon: const Icon(Icons.add),
        label: Text(t(context, 'تسجيل ألم', 'Log pain')),
      ),
      body: ListView(padding: const EdgeInsets.only(bottom: 90), children: [
        Card(
          color: AmeColors.red.withValues(alpha: 0.15),
          child: ListTile(
            leading: const Icon(Icons.emergency, color: AmeColors.red),
            title: Text(t(context, 'فحص الأعراض الطارئة', 'Emergency symptom check')),
            subtitle: Text(t(context, 'ألم الصدر، الإغماء، ضيق التنفس الشديد، أعراض عصبية مفاجئة',
                'Chest pain, fainting, severe breathlessness, sudden neurological symptoms')),
            onTap: () => showSymptomCheck(context),
          ),
        ),
        SectionCard(
          title: t(context, 'نتيجة التقييم الأولي', 'Screening result'),
          icon: Icons.fact_check,
          child: Text('${s.screeningLevel.name} — ${((p['screening_reasons'] as List?) ?? const []).join(', ')}'),
        ),
        SectionCard(
          title: t(context, 'الإصابات والقيود المسجلة', 'Recorded injuries & restrictions'),
          icon: Icons.personal_injury,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${t(context, 'إصابات سابقة/حالية', 'Injuries')}: ${p['injuries'] ?? '—'}'),
            Text('${t(context, 'عمليات جراحية', 'Surgeries')}: ${p['surgeries'] ?? '—'}'),
            Wrap(spacing: 6, children: [
              for (final r in s.restrictions) Chip(label: Text(opt(context, restrictionOptions, r))),
            ]),
            if (s.painExcluded.isNotEmpty)
              Text('${t(context, 'تمارين مستبعدة مؤقتاً بسبب الألم', 'Exercises paused due to pain')}: '
                  '${s.painExcluded.map((e) => s.exName(context, e.substring(3))).join('، ')}'),
          ]),
        ),
        SectionCard(
          title: t(context, 'العودة التدريجية للنشاط', 'Gradual return to activity'),
          icon: Icons.stairs,
          child: _ReturnToActivity(onChanged: () => setState(() {})),
        ),
        SectionCard(
          title: t(context, 'سجل الألم', 'Pain log'),
          icon: Icons.history,
          child: FutureBuilder<List<Map<String, dynamic>>>(
            future: s.db.records(s.uid, 'pain', limit: 50),
            builder: (c, snap) {
              final l = snap.data ?? [];
              if (l.isEmpty) return emptyState(context, 'لا توجد سجلات', 'No entries');
              return Column(children: [
                for (final r in l)
                  ListTile(
                    dense: true,
                    leading: CircleAvatar(
                      backgroundColor: (r['intensity'] as int) >= 7
                          ? AmeColors.red
                          : ((r['intensity'] as int) >= 4 ? AmeColors.amber : AmeColors.green),
                      child: Text('${r['intensity']}'),
                    ),
                    title: Text('${opt(context, painRegions, r['region'] as String? ?? 'other')} • ${opt(context, painTypes, r['type'] as String? ?? 'dull')}'),
                    subtitle: Text('${(r['ts'] as DateTime).toString().substring(0, 16)}'
                        '${r['exercise_id'] != null ? ' • ${s.exName(context, r['exercise_id'] as String)}' : ''}'),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () async {
                        await s.db.deleteRecord(r['id'] as int);
                        await s.refreshPainExclusions();
                        setState(() {});
                      },
                    ),
                  ),
              ]);
            },
          ),
        ),
        const Disclaimer(
          ar: 'هذا النظام لا يشخّص الإصابات ولا يغني عن المختص. القرارات مبنية على قواعد سلامة محافظة.',
          en: 'This system does not diagnose injuries and does not replace a specialist. Decisions follow conservative safety rules.',
        ),
      ]),
    );
  }
}

/// Stage-based return to activity, advanced only on a specialist's clearance
/// note or by the user when no pain >3/10 was logged for the stage.
class _ReturnToActivity extends StatelessWidget {
  final VoidCallback onChanged;
  const _ReturnToActivity({required this.onChanged});
  static const stages = [
    ['راحة نسبية وحركة دون ألم', 'Relative rest, pain-free movement'],
    ['مدى حركي وتمارين خفيفة', 'Range of motion and light exercise'],
    ['تقوية تدريجية بأحمال منخفضة', 'Progressive low-load strengthening'],
    ['أنشطة وظيفية ورياضية جزئية', 'Partial functional/sport activity'],
    ['عودة كاملة بعد موافقة المختص', 'Full return after specialist clearance'],
  ];
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final stage = (s.profile?['rta_stage'] as num?)?.toInt();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (stage == null)
        Text(t(context, 'غير مفعّل. فعّله عند وجود إصابة.', 'Not active. Enable it when recovering from an injury.')),
      for (var i = 0; i < stages.length; i++)
        if (stage != null)
          ListTile(
            dense: true,
            leading: Icon(i < stage ? Icons.check_circle : (i == stage ? Icons.radio_button_checked : Icons.radio_button_off),
                color: i <= stage ? AmeColors.green : null),
            title: Text(t(context, stages[i][0], stages[i][1])),
          ),
      Wrap(spacing: 8, children: [
        if (stage == null)
          FilledButton(
              onPressed: () async {
                await s.saveProfile({...s.profile!, 'rta_stage': 0});
                onChanged();
              },
              child: Text(t(context, 'بدء المتابعة', 'Start'))),
        if (stage != null && stage < stages.length - 1)
          FilledButton(
              onPressed: () async {
                final pain = await s.db.records(s.uid, 'pain', since: DateTime.now().subtract(const Duration(days: 7)));
                final maxPain = pain.isEmpty ? 0 : pain.map((p) => p['intensity'] as int).reduce((a, b) => a > b ? a : b);
                if (!context.mounted) return;
                if (maxPain > 3) {
                  toast(context, t(context, 'سُجّل ألم أعلى من 3/10 خلال 7 أيام. ابقَ في المرحلة الحالية أو راجع المختص.',
                      'Pain >3/10 in the last 7 days. Stay at this stage or consult a specialist.'));
                  return;
                }
                if (stage + 1 == stages.length - 1 &&
                    !await confirm(context, t(context, 'هل حصلت على موافقة المختص للعودة الكاملة؟', 'Did a specialist clear you for full return?'))) {
                  return;
                }
                await s.saveProfile({...s.profile!, 'rta_stage': stage + 1});
                await s.db.audit(s.actor, 'rta_stage', 'profile', after: '${stage + 1}');
                onChanged();
              },
              child: Text(t(context, 'المرحلة التالية', 'Next stage'))),
        if (stage != null)
          TextButton(
              onPressed: () async {
                final p = {...s.profile!}..remove('rta_stage');
                await s.saveProfile(p);
                onChanged();
              },
              child: Text(t(context, 'إنهاء', 'End'))),
      ]),
    ]);
  }
}
