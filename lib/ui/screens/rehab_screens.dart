// Rehabilitation & functional therapy. Specialists (PT/OT) manage case files
// for patients who granted consent; protocols are templates until a specialist
// approves them; the AI can never assign a protocol.
import 'package:flutter/material.dart';
import '../../core/app_state.dart';
import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../../engines/admin_engine.dart';
import '../../engines/rehab_engine.dart';
import '../../engines/reporting_engine.dart';
import '../../services/io_service.dart';
import '../widgets/common.dart';
import 'home_program_widgets.dart';
import 'library_screens.dart';

class RehabScreen extends StatefulWidget {
  const RehabScreen({super.key});
  @override
  State<RehabScreen> createState() => _RehabScreenState();
}

class _RehabScreenState extends State<RehabScreen> {
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final specialist = isSpecialist(s.role);
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text(t(context, 'التأهيل الحركي والعلاج الوظيفي', 'Rehabilitation & OT')),
          bottom: TabBar(tabs: [
            Tab(text: specialist ? t(context, 'ملفات المرضى', 'Patient files') : t(context, 'برنامجي', 'My program')),
            Tab(text: t(context, 'البروتوكولات', 'Protocols')),
          ]),
        ),
        floatingActionButton: specialist
            ? FloatingActionButton.extended(onPressed: _newCase, icon: const Icon(Icons.add), label: Text(t(context, 'ملف جديد', 'New file')))
            : null,
        body: TabBarView(children: [_cases(context, s, specialist), _protocols(context, s, specialist)]),
      ),
    );
  }

  Future<List<Map<String, dynamic>>> _consentingPatients(AppState s) async {
    final grants = await s.db.grants();
    final users = await s.db.users();
    return [
      for (final u in users)
        if (Rbac.canAccessClient(actorRole: s.role, actorId: s.uid, clientId: u['id'] as int, scope: 'rehab', grants: grants) && u['id'] != s.uid)
          Map<String, dynamic>.from(u)
    ];
  }

  Future<void> _newCase() async {
    final s = AppScope.read(context);
    final patients = await _consentingPatients(s);
    if (!mounted) return;
    if (patients.isEmpty) {
      toast(context, t(context, 'لا يوجد مرضى منحوك تفويض الوصول (الإعدادات ← الموافقات).', 'No patients have granted you access (Settings → Consents).'));
      return;
    }
    String cat = 'sports_injury';
    int pid = patients.first['id'] as int;
    final history = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => AlertDialog(
          title: Text(t(d, 'ملف تأهيل جديد', 'New rehab file')),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            DropdownButtonFormField<int>(
              value: pid,
              items: [for (final p in patients) DropdownMenuItem(value: p['id'] as int, child: Text(p['name'] as String))],
              onChanged: (v) => set(() => pid = v!),
            ),
            DropdownButtonFormField<String>(
              value: cat,
              items: [for (final k in rehabCategories.keys) DropdownMenuItem(value: k, child: Text(opt(d, rehabCategories, k)))],
              onChanged: (v) => set(() => cat = v!),
            ),
            TextField(controller: history, maxLines: 3, decoration: InputDecoration(labelText: t(d, 'التاريخ المرضي', 'Medical history'))),
          ]),
          actions: [FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(t(d, 'إنشاء', 'Create')))],
        ),
      ),
    );
    if (ok != true) return;
    final name = patients.firstWhere((p) => p['id'] == pid)['name'] as String;
    final c = RehabEngine.newCase(patientName: name, category: cat, history: history.text);
    await s.db.insertJson('rehab_cases', c, extra: {'patient_id': pid, 'therapist_id': s.uid, 'updated_at': DateTime.now().toIso8601String()});
    await s.db.audit(s.actor, 'rehab_case_created', 'rehab_cases', after: '$pid');
    setState(() {});
  }

  Widget _cases(BuildContext context, AppState s, bool specialist) => FutureBuilder<List<Map<String, dynamic>>>(
        future: specialist
            ? s.db.jsonRows('rehab_cases', where: 'therapist_id=?', args: [s.uid])
            : s.db.jsonRows('rehab_cases', where: 'patient_id=?', args: [s.uid]),
        builder: (c, snap) {
          final l = snap.data ?? [];
          if (l.isEmpty) {
            return ListView(children: [
              emptyState(
                  context,
                  specialist ? 'لا توجد ملفات بعد.' : 'لا يوجد برنامج تأهيل مخصص لك. يُنشأ البرنامج بواسطة مختص بعد منحه التفويض من الإعدادات.',
                  specialist ? 'No files yet.' : 'No rehab program assigned. A specialist creates it after you grant consent in Settings.',
                  icon: Icons.healing),
              const Disclaimer(
                  ar: 'قسم التأهيل مخصص للعمل تحت إشراف أخصائي علاج طبيعي أو وظيفي. لا يصف الذكاء الاصطناعي بروتوكولات علاجية.',
                  en: 'Rehab is designed for use under a physio/occupational therapist. The AI never prescribes therapy protocols.'),
            ]);
          }
          return ListView(children: [
            for (final r in l)
              () {
                final d = Map<String, dynamic>.from(r['data'] as Map);
                final pr = RehabEngine.progress(d);
                return ListTile(
                  leading: const Icon(Icons.folder_shared, color: AmeColors.green),
                  title: Text(d['patient_name'] as String),
                  subtitle: Text('${opt(context, rehabCategories, d['category'] as String)} • ${pr['sessions_done']}/${pr['sessions_planned']} '
                      '${t(context, 'جلسة', 'sessions')}${pr['goal_attainment_latest'] != null ? ' • ${pr['goal_attainment_latest']}%' : ''}'),
                  onTap: () async {
                    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => RehabCaseScreen(row: r, editable: specialist)));
                    setState(() {});
                  },
                );
              }(),
          ]);
        },
      );

  Widget _protocols(BuildContext context, AppState s, bool specialist) => ListView(children: [
        const Disclaimer(
            ar: 'البروتوكولات قوالب قابلة للتعديل، ولا تُستخدم إلا بعد مراجعة واعتماد مختص مرخص. البروتوكولات عالية الخطورة تتطلب اعتماداً صريحاً.',
            en: 'Protocols are editable templates usable only after review by a licensed specialist. High-risk protocols require explicit approval.'),
        for (final p in s.protocols)
          Card(
            child: ExpansionTile(
              leading: Icon(Icons.description, color: p['risk_level'] == 'high' ? AmeColors.red : (p['risk_level'] == 'moderate' ? AmeColors.amber : AmeColors.green)),
              title: Text(isAr(context) ? p['name_ar'] as String : p['name_en'] as String),
              subtitle: Text('${t(context, 'الخطورة', 'Risk')}: ${p['risk_level']} • ${p['status']}${p['approved_by'] != null ? ' • ${p['approved_by']}' : ''}'),
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${t(context, 'المجالات', 'Domains')}: ${(p['domains'] as List).join(', ')}'),
                    for (final e in (p['exercises'] as List))
                      ListTile(
                        dense: true,
                        title: Text(s.exName(context, e['id'] as String)),
                        subtitle: Text('${e['sets']} × ${e['reps']} ${e['notes_ar'] ?? ''}'),
                        onTap: () {
                          final ex = s.exercise(e['id'] as String);
                          if (ex != null) Navigator.of(context).push(MaterialPageRoute(builder: (_) => ExerciseDetailScreen(ex: ex)));
                        },
                      ),
                    Text('${t(context, 'التدرج', 'Progression')}: ${p['progression_ar'] ?? ''}'),
                    Text('${t(context, 'معايير الإيقاف', 'Stop criteria')}: ${p['stop_criteria_ar'] ?? ''}', style: const TextStyle(color: AmeColors.amber)),
                    if (specialist && p['status'] != 'approved')
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: FilledButton(
                          onPressed: () async {
                            if (!await confirm(context, t(context, 'أؤكد أنني راجعت هذا البروتوكول مهنياً وأعتمده للاستخدام.', 'I confirm I have professionally reviewed and approve this protocol.'))) return;
                            final ap = RehabEngine.approve(p, s.role, s.actor);
                            await s.db.putContent('protocol', p['id'] as String, ap, actor: s.actor, reason: 'specialist_approval');
                            await s.reloadKnowledge();
                            setState(() {});
                          },
                          child: Text(t(context, 'اعتماد البروتوكول', 'Approve protocol')),
                        ),
                      ),
                  ]),
                ),
              ],
            ),
          ),
      ]);
}

class RehabCaseScreen extends StatefulWidget {
  final Map<String, dynamic> row;
  final bool editable;
  const RehabCaseScreen({super.key, required this.row, required this.editable});
  @override
  State<RehabCaseScreen> createState() => _RehabCaseScreenState();
}

class _RehabCaseScreenState extends State<RehabCaseScreen> {
  late Map<String, dynamic> d = Map<String, dynamic>.from(widget.row['data'] as Map);
  late final ctl = {
    for (final k in ['history', 'initial_assessment', 'plan_notes'])
      k: TextEditingController(text: d[k]?.toString() ?? ''),
  };
  final planned = TextEditingController();

  @override
  void initState() {
    super.initState();
    planned.text = '${d['sessions_planned'] ?? 8}';
  }

  Future<void> _save() async {
    final s = AppScope.read(context);
    for (final e in ctl.entries) {
      d[e.key] = e.value.text;
    }
    d['sessions_planned'] = int.tryParse(planned.text) ?? d['sessions_planned'];
    await s.db.updateJson('rehab_cases', widget.row['id'] as int, d, extra: {'updated_at': DateTime.now().toIso8601String()});
    await s.db.audit(s.actor, 'rehab_case_updated', 'rehab_cases/${widget.row['id']}');
    if (mounted) toast(context, t(context, 'تم الحفظ', 'Saved'));
  }

  Future<void> _addList(String key, String titleAr, String titleEn) async {
    final v = await promptText(context, t(context, titleAr, titleEn));
    if (v == null || v.trim().isEmpty) return;
    final l = [...((d[key] as List?) ?? const [])];
    l.add(key.startsWith('goals') ? {'text': v.trim(), 'id': 'g${DateTime.now().millisecondsSinceEpoch}'} : v.trim());
    setState(() => d[key] = l);
    await _save();
  }

  Future<void> _assignProtocol() async {
    final s = AppScope.read(context);
    final pick = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (c) => SimpleDialog(children: [
        for (final p in s.protocols) SimpleDialogOption(onPressed: () => Navigator.pop(c, p), child: Text('${isAr(c) ? p['name_ar'] : p['name_en']} (${p['risk_level']}, ${p['status']})')),
      ]),
    );
    if (pick == null) return;
    final grants = await s.db.grants();
    final consent = Rbac.canAccessClient(actorRole: s.role, actorId: s.uid, clientId: widget.row['patient_id'] as int, scope: 'rehab', grants: grants);
    final dec = RehabEngine.canAssign(actorRole: s.role, protocol: pick, hasConsent: consent);
    if (!dec.allowed) {
      if (mounted) {
        toast(context, {
              'needs_approval': t(context, 'بروتوكول عالي الخطورة يحتاج اعتماد مختص أولاً (تبويب البروتوكولات).', 'High-risk protocol needs specialist approval first.'),
              'no_consent': t(context, 'لا يوجد تفويض من المريض.', 'No patient consent.'),
              'not_specialist': t(context, 'متاح للمختصين فقط.', 'Specialists only.'),
            }[dec.code] ??
            dec.code);
      }
      return;
    }
    setState(() {
      d['protocol_id'] = pick['id'];
      d['home_exercises'] = [for (final e in (pick['exercises'] as List)) Map<String, dynamic>.from(e as Map)];
      d['hep_start'] = DateTime.now().toIso8601String().substring(0, 10);
    });
    await _save();
  }

  Future<void> _addSession() async {
    final goals = [...((d['goals_short'] as List?) ?? const []), ...((d['goals_long'] as List?) ?? const [])].cast<Map>();
    var pain = 0.0;
    final scores = {for (final g in goals) g['id'] as String: 50.0};
    final notes = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (dc) => StatefulBuilder(
        builder: (dc, set) => AlertDialog(
          title: Text(t(dc, 'نتيجة الجلسة', 'Session result')),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${t(dc, 'الألم', 'Pain')}: ${pain.round()}/10'),
              Slider(value: pain, max: 10, divisions: 10, onChanged: (v) => set(() => pain = v)),
              for (final g in goals) ...[
                Text('${g['text']}: ${scores[g['id']]!.round()}%'),
                Slider(value: scores[g['id']]!, max: 100, divisions: 20, onChanged: (v) => set(() => scores[g['id'] as String] = v)),
              ],
              TextField(controller: notes, maxLines: 3, decoration: InputDecoration(labelText: t(dc, 'ملاحظات', 'Notes'))),
            ]),
          ),
          actions: [FilledButton(onPressed: () => Navigator.pop(dc, true), child: Text(t(dc, 'حفظ', 'Save')))],
        ),
      ),
    );
    if (ok != true) return;
    setState(() => d = RehabEngine.addSession(d, date: DateTime.now(), pain: pain.round(), goalScores: scores, notes: notes.text));
    await _save();
  }

  Future<void> _report() async {
    final s = AppScope.read(context);
    final pr = RehabEngine.progress(d);
    final ar = s.locale.languageCode == 'ar';
    final bytes = await ReportingEngine.pdf(
      title: ar ? 'تقرير تأهيلي — ${d['patient_name']}' : 'Rehabilitation report — ${d['patient_name']}',
      paragraphs: [
        '${ar ? 'الفئة' : 'Category'}: ${d['category']}',
        '${ar ? 'التاريخ المرضي' : 'History'}: ${d['history']}',
        '${ar ? 'التقييم الأولي' : 'Initial assessment'}: ${d['initial_assessment']}',
        '${ar ? 'المشكلات الوظيفية' : 'Functional problems'}: ${((d['functional_problems'] as List?) ?? const []).join('، ')}',
        '${ar ? 'الخطة' : 'Plan'}: ${d['plan_notes']} (${d['protocol_id'] ?? '-'})',
        '${ar ? 'التقدم' : 'Progress'}: $pr',
      ],
      tables: [
        ReportTable(ar ? 'الجلسات' : 'Sessions', ['date', 'pain', 'avg_goal_%', 'notes'], [
          for (final x in ((d['sessions'] as List?) ?? const []))
            [
              (x['date'] as String).substring(0, 10),
              x['pain'],
              () {
                final g = Map<String, dynamic>.from(x['goal_scores'] as Map);
                return g.isEmpty ? '-' : (g.values.map((v) => (v as num).toDouble()).reduce((a, b) => a + b) / g.length).round();
              }(),
              x['notes'],
            ]
        ]),
      ],
      fontData: await IoService.arabicFont(),
      rtl: ar,
      disclaimer: ar ? 'تقرير متابعة تأهيلية يُعدّه المختص. القياسات بالكاميرا تقديرية.' : 'Rehab follow-up report prepared by the specialist. Camera measurements are estimates.',
    );
    final f = await IoService.saveBytes('rehab_${widget.row['id']}_${DateTime.now().millisecondsSinceEpoch}.pdf', bytes);
    await IoService.share(f);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final ed = widget.editable;
    final pr = RehabEngine.progress(d);
    List<String> strs(String k) => ((d[k] as List?) ?? const []).map((e) => e is Map ? '${e['text']}' : '$e').toList();
    return Scaffold(
      appBar: AppBar(title: Text(d['patient_name'] as String), actions: [IconButton(onPressed: _report, icon: const Icon(Icons.picture_as_pdf))]),
      body: ListView(padding: const EdgeInsets.all(8), children: [
        StatGrid(children: [
          StatTile(label: t(context, 'الجلسات', 'Sessions'), value: '${pr['sessions_done']}/${pr['sessions_planned']}'),
          StatTile(label: t(context, 'تحقيق الأهداف', 'Goal attainment'), value: pr['goal_attainment_latest'] == null ? '—' : '${pr['goal_attainment_latest']}%',
              sub: pr['goal_attainment_change'] == null ? null : '${t(context, 'التغير', 'change')} ${pr['goal_attainment_change']}'),
          StatTile(label: t(context, 'الألم', 'Pain'), value: '${pr['pain_first'] ?? '—'} → ${pr['pain_latest'] ?? '—'}', color: AmeColors.amber),
          StatTile(label: t(context, 'تنبيهات إيقاف', 'Stop flags'), value: '${pr['stop_flags']}', color: AmeColors.red),
        ]),
        for (final k in ctl.keys)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: TextField(
              controller: ctl[k],
              readOnly: !ed,
              maxLines: 3,
              decoration: InputDecoration(
                  labelText: {
                'history': t(context, 'التاريخ المرضي', 'Medical history'),
                'initial_assessment': t(context, 'التقييم الأولي', 'Initial assessment'),
                'plan_notes': t(context, 'الخطة العلاجية', 'Treatment plan'),
              }[k]),
            ),
          ),
        if (ed) NumField(t(context, 'عدد الجلسات المخطط', 'Planned sessions'), planned, decimal: false),
        for (final (key, ar, en) in [
          ('functional_problems', 'المشكلات الوظيفية', 'Functional problems'),
          ('goals_short', 'أهداف قصيرة المدى', 'Short-term goals'),
          ('goals_long', 'أهداف طويلة المدى', 'Long-term goals'),
        ])
          SectionCard(
            title: t(context, ar, en),
            trailing: ed ? IconButton(icon: const Icon(Icons.add), onPressed: () => _addList(key, ar, en)) : null,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [for (final x in strs(key)) Text('• $x')]),
          ),
        if (ed)
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton.icon(
                onPressed: _assignProtocol,
                icon: const Icon(Icons.playlist_add),
                label: Text(t(context, 'برنامج منزلي من بروتوكول', 'Home program from protocol'))),
          ),
        HomeProgramSection(
          row: widget.row,
          data: d,
          editable: ed,
          onChanged: (nd) async {
            setState(() => d = nd);
            await _save();
          },
        ),
        SectionCard(
          title: t(context, 'نتائج الجلسات', 'Session results'),
          icon: Icons.event_note,
          trailing: ed ? IconButton(icon: const Icon(Icons.add), onPressed: _addSession) : null,
          child: Column(children: [
            for (final x in ((d['sessions'] as List?) ?? const []).reversed)
              ListTile(
                dense: true,
                leading: Icon(x['stop_flag'] == true ? Icons.warning : Icons.check, color: x['stop_flag'] == true ? AmeColors.red : AmeColors.green),
                title: Text((x['date'] as String).substring(0, 10)),
                subtitle: Text('${t(context, 'الألم', 'Pain')} ${x['pain']} • ${x['notes']}'),
              ),
          ]),
        ),
        if (ed) FilledButton(onPressed: _save, child: Text(t(context, 'حفظ الملف', 'Save file'))),
      ]),
    );
  }
}
