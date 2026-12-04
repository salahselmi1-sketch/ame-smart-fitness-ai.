// Owner / admin control panel. Every action is permission-checked (RBAC) and
// written to the audit log. Content edits are versioned and can be rolled back.
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import '../../core/app_state.dart';
import '../../core/db.dart';
import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../../engines/admin_engine.dart';
import '../../engines/calc_engine.dart';
import '../../engines/inference_engine.dart';
import '../../engines/plan_engine.dart';
import '../../engines/safety_engine.dart';
import '../../services/io_service.dart';
import '../widgets/common.dart';

const roleLabels = {
  'superAdmin': ['مالك النظام', 'Super admin (owner)'],
  'admin': ['مدير النظام', 'Admin'],
  'coach': ['مدرب رياضي', 'Coach'],
  'occupationalTherapist': ['معالج وظيفي', 'Occupational therapist'],
  'physiotherapist': ['معالج طبيعي', 'Physiotherapist'],
  'dietitian': ['أخصائي تغذية', 'Dietitian'],
  'user': ['مستخدم', 'User'],
};

const moduleLabels = {
  'camera_coach': ['المدرب بالكاميرا', 'Camera coach'],
  'nutrition': ['التغذية', 'Nutrition'],
  'food_photo': ['تصوير الطعام والباركود', 'Food photo & barcode'],
  'rehab': ['التأهيل', 'Rehabilitation'],
  'posture': ['تقييم القوام', 'Posture'],
  'voice': ['المدرب الصوتي', 'Voice coach'],
  'sensors': ['المستشعرات', 'Sensors'],
  'health_connect': ['Health Connect', 'Health Connect'],
  'directory': ['دليل المختصين', 'Directory'],
  'reports': ['التقارير', 'Reports'],
  'ai_assistant': ['المساعد الذكي (عبر خادمك)', 'AI assistant (via your server)'],
  'server_sync': ['المزامنة مع الخادم', 'Server sync'],
  'ramadan': ['وضع رمضان', 'Ramadan mode'],
};

class AdminScreen extends StatelessWidget {
  const AdminScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final tabs = <(String, String, Widget)>[
      if (s.can(Perm.manageUsers)) ('المستخدمون', 'Users', const _UsersTab()),
      if (s.can(Perm.editExercises) || s.can(Perm.editRules) || s.can(Perm.editFoods) || s.can(Perm.approveContent))
        ('المحتوى والقواعد', 'Content & rules', const _ContentTab()),
      if (s.can(Perm.toggleModules)) ('الوحدات', 'Modules', const _ModulesTab()),
      if (s.can(Perm.editAiPolicy)) ('الذكاء الاصطناعي', 'AI', const _AiTab()),
      if (s.can(Perm.viewAudit)) ('السجلات', 'Logs', const _LogsTab()),
      if (s.can(Perm.backupRestore)) ('النسخ الاحتياطي', 'Backup', const _BackupTab()),
      if (s.can(Perm.viewAudit)) ('التوصيات والإصدار', 'Insights & version', const _InsightsTab()),
    ];
    return DefaultTabController(
      length: tabs.length,
      child: Scaffold(
        appBar: AppBar(
          title: Text(t(context, 'لوحة تحكم مالك البرنامج', 'Owner control panel')),
          bottom: TabBar(isScrollable: true, tabs: [for (final x in tabs) Tab(text: t(context, x.$1, x.$2))]),
        ),
        body: TabBarView(children: [for (final x in tabs) x.$3]),
      ),
    );
  }
}

// ---------------------------------------------------------------- users
class _UsersTab extends StatefulWidget {
  const _UsersTab();
  @override
  State<_UsersTab> createState() => _UsersTabState();
}

class _UsersTabState extends State<_UsersTab> {
  Future<void> _add() async {
    final s = AppScope.read(context);
    final name = TextEditingController();
    final pin = TextEditingController();
    var role = 'user';
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => AlertDialog(
          title: Text(t(d, 'مستخدم جديد', 'New user')),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: name, decoration: InputDecoration(labelText: t(d, 'الاسم', 'Name'))),
            TextField(controller: pin, obscureText: true, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: t(d, 'رمز الدخول (6 أرقام على الأقل)', 'PIN (min 6 digits)'))),
            DropdownButtonFormField<String>(
              value: role,
              items: [
                for (final r in Role.values)
                  if (Rbac.canAssignRole(s.role, r)) DropdownMenuItem(value: r.name, child: Text(opt(d, roleLabels, r.name)))
              ],
              onChanged: (v) => set(() => role = v!),
            ),
          ]),
          actions: [FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(t(d, 'إضافة', 'Add')))],
        ),
      ),
    );
    if (ok != true || name.text.trim().isEmpty) return;
    if (pin.text.length < 6) {
      if (mounted) toast(context, t(context, 'رمز الدخول قصير', 'PIN too short'));
      return;
    }
    final id = await s.db.addUser(name.text.trim(), role, Pbkdf2.hashSecret(pin.text));
    await s.db.audit(s.actor, 'user_created', 'users/$id', after: role);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return Scaffold(
      floatingActionButton: FloatingActionButton(onPressed: _add, child: const Icon(Icons.person_add)),
      body: FutureBuilder<List<Map<String, Object?>>>(
        future: s.db.users(),
        builder: (c, snap) => ListView(children: [
          for (final u in snap.data ?? const <Map<String, Object?>>[])
            ListTile(
              leading: Icon(u['active'] == 1 ? Icons.person : Icons.person_off, color: u['active'] == 1 ? AmeColors.green : Colors.grey),
              title: Text('${u['name']}'),
              subtitle: FutureBuilder<String?>(
                future: s.db.setting('subscription_${u['id']}'),
                builder: (c, sn) => Text('${opt(context, roleLabels, u['role'] as String)} • ${t(context, 'الاشتراك', 'Plan')}: ${sn.data ?? 'free'}'),
              ),
              trailing: u['id'] == s.uid
                  ? Text(t(context, 'أنت', 'You'))
                  : PopupMenuButton<String>(
                      onSelected: (a) async {
                        final id = u['id'] as int;
                        final target = roleFromName(u['role'] as String);
                        if (!Rbac.canAssignRole(s.role, target)) {
                          toast(context, t(context, 'لا تملك صلاحية تعديل هذا المستخدم', 'You cannot modify this user'));
                          return;
                        }
                        if (a == 'toggle') {
                          await s.db.updateUser(id, {'active': u['active'] == 1 ? 0 : 1});
                          await s.db.audit(s.actor, 'user_active_toggle', 'users/$id');
                        } else if (a == 'pin') {
                          final p = await promptText(context, t(context, 'رمز جديد', 'New PIN'), obscure: true);
                          if (p != null && p.length >= 6) {
                            await s.db.updateUser(id, {'secret_hash': Pbkdf2.hashSecret(p)});
                            await s.db.audit(s.actor, 'user_pin_reset', 'users/$id');
                          }
                        } else if (a == 'sub') {
                          final v = await promptText(context, t(context, 'الاشتراك (free / premium / pro) وتاريخ الانتهاء', 'Plan (free / premium / pro) and expiry'),
                              initial: await s.db.setting('subscription_$id') ?? 'free');
                          if (v != null) {
                            await s.db.setSetting('subscription_$id', v.trim());
                            await s.db.audit(s.actor, 'subscription_set', 'users/$id', after: v.trim());
                          }
                        } else if (a == 'delete') {
                          if (!await confirm(context, t(context, 'حذف المستخدم وكل بياناته نهائياً؟', 'Delete the user and all their data permanently?'))) return;
                          await s.db.deleteUserData(id);
                          await s.db.audit(s.actor, 'user_deleted', 'users/$id');
                        } else if (a.startsWith('role:')) {
                          final r = a.substring(5);
                          if (!s.can(Perm.manageRoles) && !Rbac.canAssignRole(s.role, roleFromName(r))) return;
                          await s.db.updateUser(id, {'role': r});
                          await s.db.audit(s.actor, 'role_changed', 'users/$id', before: u['role'] as String, after: r);
                        }
                        setState(() {});
                      },
                      itemBuilder: (_) => [
                        PopupMenuItem(value: 'toggle', child: Text(u['active'] == 1 ? t(context, 'تعطيل', 'Deactivate') : t(context, 'تفعيل', 'Activate'))),
                        PopupMenuItem(value: 'pin', child: Text(t(context, 'إعادة تعيين الرمز', 'Reset PIN'))),
                        PopupMenuItem(value: 'sub', child: Text(t(context, 'إدارة الاشتراك', 'Manage subscription'))),
                        for (final r in Role.values)
                          if (Rbac.canAssignRole(s.role, r)) PopupMenuItem(value: 'role:${r.name}', child: Text('→ ${opt(context, roleLabels, r.name)}')),
                        PopupMenuItem(value: 'delete', child: Text(t(context, 'حذف', 'Delete'), style: const TextStyle(color: AmeColors.red))),
                      ],
                    ),
            ),
          const Disclaimer(
              ar: 'الاشتراكات هنا تصنيف إداري فقط؛ لا توجد بوابة دفع مدمجة. لا يستطيع المختصون رؤية بيانات أي مستخدم دون تفويض منه.',
              en: 'Subscriptions here are an administrative label only; no payment gateway is integrated. Professionals cannot see any user data without that user\'s consent.'),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------- content
class _ContentTab extends StatefulWidget {
  const _ContentTab();
  @override
  State<_ContentTab> createState() => _ContentTabState();
}

class _ContentTabState extends State<_ContentTab> {
  String entity = 'rule';
  String q = '';

  static const entityPerm = {
    'exercise': Perm.editExercises,
    'food': Perm.editFoods,
    'rule': Perm.editRules,
    'protocol': Perm.editSportProtocols,
    'pose_rules': Perm.editRules,
  };

  List<Map<String, dynamic>> _items(AppState s) {
    switch (entity) {
      case 'exercise':
        return s.exercises;
      case 'food':
        return s.foods.map((f) => f.toJson()).toList();
      case 'protocol':
        return s.protocols;
      case 'pose_rules':
        return [{...s.poseRules, 'id': 'all'}];
      default:
        return s.rules;
    }
  }

  List<String> _validate(Map<String, dynamic> d) {
    final e = <String>[];
    if (entity == 'rule') return InferenceEngine.validateRule(d);
    if (entity == 'pose_rules') {
      if (d['rules'] is! Map) e.add('rules must be an object');
      return e;
    }
    for (final k in (entity == 'exercise'
        ? ['id', 'name_ar', 'name_en', 'category', 'primary', 'level', 'equipment', 'contraindications', 'alternatives']
        : entity == 'food'
            ? ['id', 'name_ar', 'name_en', 'kcal', 'protein', 'carb', 'fat']
            : ['id', 'name_ar', 'risk_level', 'exercises'])) {
      if (!d.containsKey(k)) e.add('missing $k');
    }
    if (entity == 'protocol' && d['risk_level'] == 'high' && d['status'] == 'approved' && (d['approved_by'] == null)) {
      e.add('high-risk protocol cannot be approved without approved_by');
    }
    return e;
  }

  Future<void> _edit(Map<String, dynamic>? item) async {
    final s = AppScope.read(context);
    final c = TextEditingController(text: const JsonEncoder.withIndent('  ').convert(item ?? {'id': ''}));
    final reason = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text('${t(d, 'تحرير', 'Edit')} $entity'),
        content: SizedBox(
          width: 600,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Expanded(
              child: TextField(controller: c, maxLines: null, expands: true, style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
            ),
            TextField(controller: reason, decoration: InputDecoration(labelText: t(d, 'سبب التعديل (يُسجّل)', 'Reason (logged)'))),
          ]),
        ),
        actions: [
          if (item != null)
            TextButton(
              onPressed: () async {
                if (await confirm(d, t(d, 'حذف هذا العنصر؟ (يمكن التراجع من السجل)', 'Delete this item? (can be rolled back)'))) {
                  await s.db.putContent(entity, item['id'] as String, {'deleted': true}, actor: s.actor, reason: 'delete');
                  if (d.mounted) Navigator.pop(d, false);
                }
              },
              child: Text(t(d, 'حذف', 'Delete'), style: const TextStyle(color: AmeColors.red)),
            ),
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(t(d, 'إلغاء', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(t(d, 'حفظ', 'Save'))),
        ],
      ),
    );
    if (ok != true) {
      await s.reloadKnowledge();
      setState(() {});
      return;
    }
    Map<String, dynamic> data;
    try {
      data = Map<String, dynamic>.from(jsonDecode(c.text) as Map);
    } catch (e) {
      if (mounted) toast(context, 'JSON: $e');
      return;
    }
    final errs = _validate(data);
    if (errs.isNotEmpty) {
      if (mounted) toast(context, errs.join(' • '));
      return;
    }
    final status = s.can(Perm.approveContent) || s.role == Role.superAdmin ? 'approved' : 'pending';
    final id = entity == 'pose_rules' ? 'all' : data['id'] as String;
    if (entity == 'pose_rules') data.remove('id');
    await s.db.putContent(entity, id, data, actor: s.actor, status: status, reason: reason.text);
    await s.reloadKnowledge();
    if (mounted) {
      toast(context, status == 'approved' ? t(context, 'تم الحفظ والاعتماد', 'Saved & approved') : t(context, 'تم الحفظ بانتظار الاعتماد', 'Saved, pending approval'));
      setState(() {});
    }
  }

  Future<void> _history(String id) async {
    final s = AppScope.read(context);
    final h = await s.db.contentHistory(entity, id);
    if (!mounted) return;
    await showDialog(
      context: context,
      builder: (d) => AlertDialog(
        title: Text('${t(d, 'سجل الإصدارات', 'Version history')}: $id'),
        content: SizedBox(
          width: 500,
          child: h.isEmpty
              ? Text(t(d, 'لا توجد تعديلات — النسخة المدمجة', 'No edits — bundled version'))
              : ListView(shrinkWrap: true, children: [
                  for (final v in h)
                    ListTile(
                      dense: true,
                      title: Text('v${v['version']} • ${v['status']} • ${v['actor']}'),
                      subtitle: Text('${(v['ts'] as String).substring(0, 16)} ${v['reason'] ?? ''}'),
                      trailing: Wrap(children: [
                        if (v['status'] == 'pending' && s.can(Perm.approveContent))
                          IconButton(
                            tooltip: t(d, 'اعتماد', 'Approve'),
                            icon: const Icon(Icons.verified, color: AmeColors.green),
                            onPressed: () async {
                              await s.db.putContent(entity, id, jsonDecode(v['data'] as String) as Object, actor: s.actor, reason: 'approve_v${v['version']}');
                              if (d.mounted) Navigator.pop(d);
                            },
                          ),
                        if (s.can(Perm.rollback))
                          IconButton(
                            tooltip: t(d, 'التراجع إلى هذا الإصدار', 'Roll back to this version'),
                            icon: const Icon(Icons.restore),
                            onPressed: () async {
                              await s.db.putContent(entity, id, jsonDecode(v['data'] as String) as Object, actor: s.actor, reason: 'rollback_to_v${v['version']}');
                              if (d.mounted) Navigator.pop(d);
                            },
                          ),
                      ]),
                    ),
                ]),
        ),
      ),
    );
    await s.reloadKnowledge();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final items = _items(s).where((x) => q.isEmpty || jsonEncode(x).toLowerCase().contains(q.toLowerCase())).toList();
    final canEdit = s.can(entityPerm[entity]!) || s.role == Role.superAdmin;
    return Scaffold(
      floatingActionButton: canEdit && entity != 'pose_rules' ? FloatingActionButton(onPressed: () => _edit(null), child: const Icon(Icons.add)) : null,
      body: Column(children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.all(8),
          child: SegmentedButton<String>(
            segments: [
              ButtonSegment(value: 'rule', label: Text(t(context, 'قواعد الاستنتاج', 'Inference rules'))),
              ButtonSegment(value: 'exercise', label: Text(t(context, 'التمارين', 'Exercises'))),
              ButtonSegment(value: 'food', label: Text(t(context, 'الأغذية', 'Foods'))),
              ButtonSegment(value: 'protocol', label: Text(t(context, 'البروتوكولات', 'Protocols'))),
              ButtonSegment(value: 'pose_rules', label: Text(t(context, 'معايير الكاميرا', 'Camera criteria'))),
            ],
            selected: {entity},
            onSelectionChanged: (v) => setState(() => entity = v.first),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: TextField(decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: t(context, 'بحث', 'Search')), onChanged: (v) => setState(() => q = v)),
        ),
        Expanded(
          child: ListView.builder(
            itemCount: items.length,
            itemBuilder: (c, i) {
              final it = items[i];
              final id = '${it['id']}';
              return ListTile(
                dense: true,
                title: Text(entity == 'rule' ? '$id (p${it['priority']})' : '${it['name_ar'] ?? id}'),
                subtitle: Text(entity == 'rule' ? '${it['action']} • ${it['enabled'] == false ? 'disabled' : 'enabled'}' : id),
                trailing: Wrap(children: [
                  IconButton(icon: const Icon(Icons.history), onPressed: () => _history(id)),
                  if (canEdit) IconButton(icon: const Icon(Icons.edit), onPressed: () => _edit(it)),
                ]),
              );
            },
          ),
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------- modules
class _ModulesTab extends StatelessWidget {
  const _ModulesTab();
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return ListView(children: [
      for (final k in s.modules.keys)
        SwitchListTile(value: s.modules[k] == true, onChanged: (v) => s.setModule(k, v), title: Text(opt(context, moduleLabels, k))),
      const Disclaimer(
          ar: 'لا يمكن تعطيل نظام السلامة (فحص الأعراض الطارئة، إيقاف التمرين عند الألم) لأنه جزء أساسي من البرنامج.',
          en: 'The safety system (emergency symptom check, stopping on pain) cannot be disabled; it is a core part of the app.'),
    ]);
  }
}

// ---------------------------------------------------------------- AI
class _AiTab extends StatefulWidget {
  const _AiTab();
  @override
  State<_AiTab> createState() => _AiTabState();
}

class _AiTabState extends State<_AiTab> {
  late Set<String> enabled;
  late String provider;
  late final TextEditingController instr;
  final url = TextEditingController();

  @override
  void initState() {
    super.initState();
    final s = AppScope.read(context);
    enabled = {...s.aiPolicy.enabled};
    provider = s.aiPolicy.provider;
    instr = TextEditingController(text: s.aiPolicy.systemInstructions);
    s.db.setting('server_url').then((v) => url.text = v ?? '');
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return ListView(padding: const EdgeInsets.all(12), children: [
      DropdownButtonFormField<String>(
        value: provider,
        decoration: InputDecoration(labelText: t(context, 'مزود الذكاء الاصطناعي', 'AI provider')),
        items: [
          DropdownMenuItem(value: 'none', child: Text(t(context, 'بدون (قواعد محلية فقط)', 'None (local rules only)'))),
          DropdownMenuItem(value: 'server_proxy', child: Text(t(context, 'عبر خادمك (يحدد المزود والمفتاح)', 'Via your server (holds provider & key)'))),
        ],
        onChanged: (v) => setState(() => provider = v!),
      ),
      TextField(controller: url, decoration: InputDecoration(labelText: t(context, 'عنوان الخادم https://', 'Server URL https://'))),
      const SizedBox(height: 8),
      Text(t(context, 'القدرات المسموحة', 'Allowed capabilities'), style: Theme.of(context).textTheme.titleSmall),
      for (final c in AiPolicy.maxCapabilities)
        CheckboxListTile(value: enabled.contains(c), onChanged: (v) => setState(() => v == true ? enabled.add(c) : enabled.remove(c)), title: Text(c)),
      Text(t(context, 'محظور دائماً (لا يمكن تفعيله):', 'Always forbidden (cannot be enabled):'), style: const TextStyle(color: AmeColors.red)),
      Text(AiPolicy.forbidden.join(' • ')),
      const SizedBox(height: 8),
      TextField(controller: instr, maxLines: 6, decoration: InputDecoration(labelText: t(context, 'تعليمات المالك للذكاء الاصطناعي', 'Owner instructions for the AI'))),
      ExpansionTile(title: Text(t(context, 'المقدمة الثابتة (غير قابلة للتجاوز)', 'Locked preamble (cannot be overridden)')), children: [
        Padding(padding: const EdgeInsets.all(8), child: Text(AiPolicy.lockedPreamble, style: Theme.of(context).textTheme.bodySmall)),
      ]),
      FilledButton(
        onPressed: () async {
          final u = url.text.trim();
          if (u.isNotEmpty && !u.startsWith('https://')) {
            toast(context, t(context, 'يجب أن يبدأ العنوان بـ https://', 'URL must start with https://'));
            return;
          }
          await s.setAiPolicy(AiPolicy(enabled: enabled, provider: provider, systemInstructions: instr.text));
          if (u.isNotEmpty) await s.db.setSetting('server_url', u);
          if (context.mounted) toast(context, t(context, 'تم الحفظ', 'Saved'));
        },
        child: Text(t(context, 'حفظ', 'Save')),
      ),
      const Disclaimer(
          ar: 'مفاتيح API لا تُخزَّن داخل التطبيق إطلاقاً. تُدار على خادمك (server/.env) ويتصل التطبيق بالخادم فقط. التطبيق يعمل بالكامل دون الذكاء الاصطناعي أو الإنترنت.',
          en: 'API keys are never stored in the app. They live on your server (server/.env); the app only talks to your server. The app works fully without AI or internet.'),
    ]);
  }
}

// ---------------------------------------------------------------- logs
String _short(String v) => v.length > 80 ? '${v.substring(0, 80)}…' : v;

class _LogsTab extends StatelessWidget {
  const _LogsTab();
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return DefaultTabController(
      length: 2,
      child: Column(children: [
        TabBar(tabs: [Tab(text: t(context, 'سجل التعديلات', 'Audit log')), Tab(text: t(context, 'تقارير الأخطاء', 'Error reports'))]),
        Expanded(
          child: TabBarView(children: [
            FutureBuilder<List<Map<String, Object?>>>(
              future: s.db.auditLog(),
              builder: (c, snap) => ListView(children: [
                for (final a in snap.data ?? const <Map<String, Object?>>[])
                  ListTile(dense: true, title: Text('${a['action']} • ${a['entity'] ?? ''}'), subtitle: Text('${(a['ts'] as String).substring(0, 19)} • ${a['actor']}${a['after'] != null ? ' • ${_short('${a['after']}')}' : ''}')),
              ]),
            ),
            FutureBuilder<List<Map<String, Object?>>>(
              future: s.db.errors(),
              builder: (c, snap) => ListView(children: [
                for (final e in snap.data ?? const <Map<String, Object?>>[])
                  ExpansionTile(title: Text('${e['message']}', maxLines: 2), subtitle: Text('${e['ts']}'), children: [Text('${e['stack'] ?? ''}', style: const TextStyle(fontSize: 10))]),
                if ((snap.data ?? []).isEmpty) emptyState(context, 'لا توجد أخطاء مسجلة', 'No errors recorded'),
              ]),
            ),
          ]),
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------- backup
class _BackupTab extends StatefulWidget {
  const _BackupTab();
  @override
  State<_BackupTab> createState() => _BackupTabState();
}

class _BackupTabState extends State<_BackupTab> {
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return FutureBuilder<List<File>>(
      future: IoService.listBackups(),
      builder: (c, snap) => ListView(padding: const EdgeInsets.all(12), children: [
        FilledButton.icon(
          icon: const Icon(Icons.backup),
          label: Text(t(context, 'إنشاء نسخة احتياطية مشفرة', 'Create encrypted backup')),
          onPressed: () async {
            final p = await promptText(context, t(context, 'كلمة مرور النسخة (8 أحرف على الأقل)', 'Backup password (min 8 chars)'), obscure: true);
            if (p == null || p.length < 8) return;
            final f = await IoService.backup(s.db, p);
            await s.db.audit(s.actor, 'backup_created', f.path.split('/').last);
            if (!context.mounted) return;
            setState(() {});
            if (await confirm(context, t(context, 'مشاركة الملف لحفظه خارج الهاتف؟', 'Share the file to keep it off the phone?'))) await IoService.share(f);
          },
        ),
        const SizedBox(height: 12),
        for (final f in snap.data ?? const <File>[])
          ListTile(
            leading: const Icon(Icons.lock),
            title: Text(f.path.split('/').last),
            subtitle: Text('${(f.lengthSync() / 1024).toStringAsFixed(0)} KB'),
            trailing: TextButton(
              child: Text(t(context, 'استعادة', 'Restore')),
              onPressed: () async {
                if (!await confirm(context, t(context, 'ستُستبدل كل البيانات الحالية بمحتوى النسخة. متابعة؟', 'All current data will be replaced by the backup. Continue?'))) return;
                final p = await promptText(context, t(context, 'كلمة المرور', 'Password'), obscure: true);
                if (p == null) return;
                try {
                  await IoService.restore(s.db, f, p);
                  await s.db.audit(s.actor, 'backup_restored', f.path.split('/').last);
                  await s.reloadKnowledge();
                  if (context.mounted) toast(context, t(context, 'تمت الاستعادة — سجّل الدخول مجدداً', 'Restored — please sign in again'));
                  s.logout();
                } catch (e) {
                  if (context.mounted) toast(context, t(context, 'فشلت الاستعادة: كلمة مرور خاطئة أو ملف تالف', 'Restore failed: wrong password or corrupt file'));
                }
              },
            ),
          ),
        Disclaimer(
            ar: 'النسخ مشفرة بـ AES-256-GCM بمفتاح مشتق من كلمة المرور (PBKDF2). إصدار المخطط: ${AppDb.schemaVersion}.',
            en: 'Backups are AES-256-GCM encrypted with a password-derived key (PBKDF2). Schema version: ${AppDb.schemaVersion}.'),
      ]),
    );
  }
}

// ---------------------------------------------------------------- insights
class _InsightsTab extends StatelessWidget {
  const _InsightsTab();
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return FutureBuilder(
      future: s.db.db.rawQuery("SELECT data FROM records WHERE kind='recommendation_run' ORDER BY id DESC LIMIT 1000"),
      builder: (c, snap) {
        final counts = <String, int>{};
        for (final r in snap.data ?? const <Map<String, Object?>>[]) {
          for (final id in ((jsonDecode(r['data'] as String) as Map)['rules'] as List? ?? const [])) {
            counts['$id'] = (counts['$id'] ?? 0) + 1;
          }
        }
        final keys = counts.keys.toList()..sort((a, b) => counts[b]!.compareTo(counts[a]!));
        return ListView(padding: const EdgeInsets.all(12), children: [
          Text(t(context, 'عدد مرات إصدار كل توصية (إحصاء مجمّع دون بيانات شخصية)', 'How often each recommendation fired (aggregated, no personal data)'),
              style: Theme.of(context).textTheme.titleSmall),
          for (final k in keys) ListTile(dense: true, title: Text(k), trailing: Text('${counts[k]}')),
          if (keys.isEmpty) emptyState(context, 'لا توجد بيانات بعد', 'No data yet'),
          const Divider(),
          ListTile(title: const Text('App'), trailing: const Text('1.0.0+1')),
          ListTile(title: Text(t(context, 'إصدار قاعدة البيانات', 'Database schema')), trailing: Text('${AppDb.schemaVersion}')),
          ListTile(title: Text(t(context, 'معايير الكاميرا', 'Camera criteria')), trailing: Text('v${s.poseRules['version']}')),
          ListTile(title: Text(t(context, 'القواعد / التمارين / الأغذية', 'Rules / exercises / foods')), trailing: Text('${s.rules.length} / ${s.exercises.length} / ${s.foods.length}')),
        ]);
      },
    );
  }
}

// ---------------------------------------------------------------- professionals
/// Clients who granted the signed-in professional access.
class ClientsScreen extends StatelessWidget {
  const ClientsScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(t(context, 'العملاء المفوَّضون', 'Assigned clients'))),
      body: FutureBuilder(
        future: Future.wait([s.db.users(), s.db.grants()]),
        builder: (c, snap) {
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final users = snap.data![0] as List<Map<String, Object?>>;
          final grants = snap.data![1] as List<Map<String, dynamic>>;
          final mine = grants.where((g) => g['grantee_id'] == s.uid && g['revoked'] != true).toList();
          if (mine.isEmpty) return emptyState(context, 'لا يوجد عملاء منحوك التفويض', 'No clients have granted you access');
          return ListView(children: [
            for (final g in mine)
              () {
                final u = users.firstWhere((x) => x['id'] == g['client_id'], orElse: () => {'name': '?', 'id': g['client_id']});
                return ListTile(
                  leading: const Icon(Icons.person, color: AmeColors.green),
                  title: Text('${u['name']}'),
                  subtitle: Text('${t(context, 'النطاق', 'Scope')}: ${g['scope']}'),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => _ClientDetail(clientId: g['client_id'] as int, name: '${u['name']}'))),
                );
              }(),
          ]);
        },
      ),
    );
  }
}

class _ClientDetail extends StatelessWidget {
  final int clientId;
  final String name;
  const _ClientDetail({required this.clientId, required this.name});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(name)),
      body: FutureBuilder(
        future: Future.wait([
          s.db.grants(),
          s.db.profile(clientId),
          s.db.records(clientId, 'weight', limit: 10),
          s.db.records(clientId, 'session', limit: 20),
          s.db.records(clientId, 'meal', since: DateTime.now().subtract(const Duration(days: 7))),
        ]),
        builder: (c, snap) {
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final grants = snap.data![0] as List<Map<String, dynamic>>;
          bool can(String scope) => Rbac.canAccessClient(actorRole: s.role, actorId: s.uid, clientId: clientId, scope: scope, grants: grants);
          final p = snap.data![1] as Map<String, dynamic>?;
          final w = snap.data![2] as List<Map<String, dynamic>>;
          final sess = snap.data![3] as List<Map<String, dynamic>>;
          final meals = snap.data![4] as List<Map<String, dynamic>>;
          return ListView(padding: const EdgeInsets.all(12), children: [
            if (can('training')) ...[
              Text(t(context, 'التدريب', 'Training'), style: Theme.of(context).textTheme.titleMedium),
              Text('${t(context, 'الهدف', 'Goal')}: ${goalLabel(context, p?['goal'] as String? ?? 'fitness')} • ${p?['fitness_level'] ?? ''}'),
              Text('${t(context, 'آخر وزن', 'Last weight')}: ${w.isEmpty ? '—' : w.first['kg']} • ${t(context, 'جلسات', 'Sessions')}: ${sess.length}'),
              if (s.can(Perm.writeClientPlan) && p != null)
                FilledButton(
                  onPressed: () async {
                    final screening = SafetyLevel.values.firstWhere((l) => l.name == p['screening_level'], orElse: () => SafetyLevel.ok);
                    if (screening == SafetyLevel.needsClearance) {
                      toast(context, t(context, 'العميل يحتاج موافقة طبية أولاً', 'Client needs medical clearance first'));
                      return;
                    }
                    final cond = {...((p['restrictions'] as List?) ?? const []).cast<String>(), ...((p['conditions'] as List?) ?? const []).cast<String>()};
                    final age = (p['age'] as num?)?.toInt() ?? 30;
                    final plan = PlanEngine(s.exercises).generate(PlanInput(
                      goal: goalFromName(p['goal'] as String? ?? 'fitness'),
                      level: p['fitness_level'] as String? ?? 'beginner',
                      daysPerWeek: (p['days_per_week'] as num?)?.toInt() ?? 3,
                      minutesPerSession: (p['minutes_per_session'] as num?)?.toInt() ?? 40,
                      equipment: {...((p['equipment'] as List?) ?? const ['none']).cast<String>(), 'none'},
                      restrictions: cond,
                      hiitAllowed: SafetyEngine.hiitAllowed(screening: screening, level: p['fitness_level'] as String? ?? 'beginner', age: age, conditions: cond),
                      age: age,
                    ));
                    plan['changes'] = [{'rule': 'coach:${s.actor}', 'change': 'plan_created_by_coach'}];
                    await s.db.savePlan(clientId, 'training', plan);
                    await s.db.audit(s.actor, 'client_plan_written', 'users/$clientId');
                    if (context.mounted) toast(context, t(context, 'تم إنشاء خطة للعميل', 'Plan created for client'));
                  },
                  child: Text(t(context, 'إنشاء خطة تدريب للعميل', 'Create training plan for client')),
                ),
            ],
            if (can('nutrition')) ...[
              const Divider(),
              Text(t(context, 'التغذية', 'Nutrition'), style: Theme.of(context).textTheme.titleMedium),
              Text('${t(context, 'وجبات مسجلة (7 أيام)', 'Logged meals (7 d)')}: ${meals.length}'),
              Text('${t(context, 'الحساسية', 'Allergies')}: ${((p?['allergies'] as List?) ?? const []).join(', ')}'),
            ],
            if (!can('training') && !can('nutrition'))
              Text(t(context, 'التفويض الحالي لا يشمل هذه البيانات.', 'Current consent does not cover this data.')),
          ]);
        },
      ),
    );
  }
}
