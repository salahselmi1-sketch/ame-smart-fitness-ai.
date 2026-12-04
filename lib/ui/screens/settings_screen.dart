import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../../core/app_state.dart';
import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../../engines/admin_engine.dart';
import '../../services/io_service.dart';
import '../widgets/common.dart';
import 'admin_screens.dart' show roleLabels;
import 'onboarding_screen.dart';

const consentScopes = {
  'training': ['التدريب', 'Training'],
  'nutrition': ['التغذية', 'Nutrition'],
  'rehab': ['التأهيل', 'Rehabilitation'],
  'all': ['كل البيانات', 'All data'],
};

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  Future<void> _grant() async {
    final s = AppScope.read(context);
    final pros = (await s.db.users()).where((u) => u['id'] != s.uid && Rbac.can(roleFromName(u['role'] as String), Perm.viewAssignedClients)).toList();
    if (!mounted) return;
    if (pros.isEmpty) {
      toast(context, t(context, 'لا يوجد مختصون مسجلون على هذا الجهاز', 'No professionals registered on this device'));
      return;
    }
    int who = pros.first['id'] as int;
    String scope = 'training';
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => AlertDialog(
          title: Text(t(d, 'منح تفويض الوصول', 'Grant access')),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            DropdownButtonFormField<int>(
              value: who,
              items: [for (final u in pros) DropdownMenuItem(value: u['id'] as int, child: Text('${u['name']} (${opt(d, roleLabels, u['role'] as String)})'))],
              onChanged: (v) => set(() => who = v!),
            ),
            DropdownButtonFormField<String>(
              value: scope,
              items: [for (final k in consentScopes.keys) DropdownMenuItem(value: k, child: Text(opt(d, consentScopes, k)))],
              onChanged: (v) => set(() => scope = v!),
            ),
            const SizedBox(height: 8),
            Text(t(d, 'يمكنك سحب التفويض في أي وقت.', 'You can revoke access at any time.'), style: Theme.of(d).textTheme.bodySmall),
          ]),
          actions: [FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(t(d, 'منح', 'Grant')))],
        ),
      ),
    );
    if (ok != true) return;
    await s.db.addGrant(s.uid, who, scope);
    await s.db.audit(s.actor, 'consent_granted', 'grants', after: '$who:$scope');
    setState(() {});
  }

  Future<void> _exportMine() async {
    final s = AppScope.read(context);
    final all = await s.db.exportAll();
    final mine = {
      'exported_at': DateTime.now().toIso8601String(),
      'profile': await s.db.profile(s.uid),
      'records': (all['records'] as List).where((r) => (r as Map)['user_id'] == s.uid).toList(),
      'plans': (all['plans'] as List).where((r) => (r as Map)['user_id'] == s.uid).toList(),
    };
    final f = await IoService.saveBytes('my_data_${DateTime.now().millisecondsSinceEpoch}.json',
        Uint8List.fromList(utf8.encode(const JsonEncoder.withIndent(' ').convert(mine))));
    await s.db.audit(s.actor, 'user_data_export', 'self');
    await IoService.share(f);
  }

  Future<void> _deleteMe() async {
    final s = AppScope.read(context);
    if (s.role == Role.superAdmin) {
      toast(context, t(context, 'لا يمكن حذف حساب المالك من هنا. انقل الملكية أولاً.', 'The owner account cannot be deleted here. Transfer ownership first.'));
      return;
    }
    if (!await confirm(context, t(context, 'سيتم حذف حسابك وكل بياناتك وصورك نهائياً. متابعة؟', 'Your account, data and photos will be permanently deleted. Continue?'))) return;
    for (final p in await s.db.photos(s.uid)) {
      try {
        File(p['path'] as String).deleteSync();
      } catch (_) {}
      await s.db.deletePhoto(p['id'] as int);
    }
    final id = s.uid;
    await s.db.deleteUserData(id);
    await s.db.audit('$id', 'account_deleted', 'users/$id');
    s.logout();
    if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
  }

  Future<void> _sync() async {
    final s = AppScope.read(context);
    final sync = SyncService(s.db);
    final url = await promptText(context, t(context, 'عنوان الخادم (https://)', 'Server URL (https://)'), initial: await s.db.setting('server_url') ?? 'https://');
    if (url == null || !url.startsWith('https://') || !mounted) return;
    final user = await promptText(context, t(context, 'اسم المستخدم على الخادم', 'Server username'));
    if (user == null || !mounted) return;
    final pass = await promptText(context, t(context, 'كلمة المرور', 'Password'), obscure: true);
    if (pass == null) return;
    try {
      final err = await sync.login(url, user, pass);
      if (err != null) {
        if (mounted) toast(context, err);
        return;
      }
      final n = await sync.push(s.uid);
      await s.db.audit(s.actor, 'sync_push', 'records', after: '$n');
      if (mounted) toast(context, '${t(context, 'تمت مزامنة', 'Synced')} $n');
    } catch (e) {
      if (mounted) toast(context, '${t(context, 'تعذر الاتصال', 'Connection failed')}: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(t(context, 'الإعدادات', 'Settings'))),
      body: ListView(children: [
        ListTile(
          leading: const Icon(Icons.person),
          title: Text(t(context, 'تعديل الملف الشخصي والتقييم الأولي', 'Edit profile & screening')),
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const OnboardingScreen(editing: true))),
        ),
        ListTile(
          leading: const Icon(Icons.language),
          title: Text(t(context, 'اللغة', 'Language')),
          trailing: SegmentedButton<String>(
            segments: const [ButtonSegment(value: 'ar', label: Text('العربية')), ButtonSegment(value: 'en', label: Text('English'))],
            selected: {s.locale.languageCode},
            onSelectionChanged: (v) => s.setLocale(v.first),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.dark_mode),
          title: Text(t(context, 'المظهر', 'Theme')),
          trailing: SegmentedButton<ThemeMode>(
            segments: [
              ButtonSegment(value: ThemeMode.dark, label: Text(t(context, 'داكن', 'Dark'))),
              ButtonSegment(value: ThemeMode.light, label: Text(t(context, 'فاتح', 'Light'))),
            ],
            selected: {s.themeMode},
            onSelectionChanged: (v) => s.setTheme(v.first),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.text_fields),
          title: Text('${t(context, 'حجم الخط', 'Text size')}: ${(s.textScale * 100).round()}%'),
          subtitle: Slider(value: s.textScale, min: 0.85, max: 1.6, divisions: 15, onChanged: s.setTextScale),
        ),
        FutureBuilder<String?>(
          future: s.db.setting('emergency_number'),
          builder: (c, snap) => ListTile(
            leading: const Icon(Icons.emergency, color: AmeColors.red),
            title: Text(t(context, 'رقم الطوارئ', 'Emergency number')),
            subtitle: Text(snap.data ?? '101'),
            onTap: () async {
              final v = await promptText(context, t(context, 'رقم الطوارئ المحلي', 'Local emergency number'), initial: snap.data ?? '101');
              if (v != null && RegExp(r'^[0-9+]{2,15}$').hasMatch(v.trim())) {
                await s.db.setSetting('emergency_number', v.trim());
                setState(() {});
              }
            },
          ),
        ),
        const Divider(),
        SectionCard(
          title: t(context, 'الموافقات وتفويض المختصين', 'Consents & professional access'),
          icon: Icons.verified_user,
          trailing: IconButton(icon: const Icon(Icons.add), onPressed: _grant),
          child: FutureBuilder(
            future: Future.wait([s.db.grants(), s.db.users()]),
            builder: (c, snap) {
              if (!snap.hasData) return const SizedBox();
              final g = (snap.data![0] as List<Map<String, dynamic>>).where((x) => x['client_id'] == s.uid && x['revoked'] != true).toList();
              final users = snap.data![1] as List<Map<String, Object?>>;
              if (g.isEmpty) return Text(t(context, 'لم تمنح أي مختص وصولاً لبياناتك.', 'You have not granted any professional access.'));
              return Column(children: [
                for (final x in g)
                  ListTile(
                    dense: true,
                    title: Text('${users.firstWhere((u) => u['id'] == x['grantee_id'], orElse: () => {'name': '?'})['name']}'),
                    subtitle: Text(opt(context, consentScopes, x['scope'] as String)),
                    trailing: TextButton(
                      onPressed: () async {
                        await s.db.revokeGrant(x['id'] as int);
                        await s.db.audit(s.actor, 'consent_revoked', 'grants/${x['id']}');
                        setState(() {});
                      },
                      child: Text(t(context, 'سحب', 'Revoke')),
                    ),
                  ),
              ]);
            },
          ),
        ),
        ListTile(leading: const Icon(Icons.download), title: Text(t(context, 'تصدير بياناتي (JSON)', 'Export my data (JSON)')), onTap: _exportMine),
        if (s.modules['server_sync'] == true)
          ListTile(leading: const Icon(Icons.cloud_sync), title: Text(t(context, 'المزامنة مع الخادم (اختيارية)', 'Server sync (optional)')), onTap: _sync),
        ListTile(
          leading: const Icon(Icons.privacy_tip),
          title: Text(t(context, 'الخصوصية', 'Privacy')),
          onTap: () => showDialog(
            context: context,
            builder: (d) => AlertDialog(
              content: SingleChildScrollView(
                child: Text(t(d,
                    '• تُحلَّل صور الكاميرا داخل الهاتف ولا تُسجَّل أو تُرفع.\n• لا يُسجَّل فيديو إطلاقاً.\n• صور التقدم تبقى داخل التطبيق ويمكن حذفها.\n• البيانات الحساسة مشفرة والنسخ الاحتياطية مشفرة بكلمة مرور.\n• المزامنة مع الخادم اختيارية ومعطلة افتراضياً.\n• لا تُستخدم بياناتك لتدريب أي نموذج.\n• يمكنك تصدير بياناتك أو حذف حسابك في أي وقت.',
                    '• Camera frames are analysed on the phone, never recorded or uploaded.\n• No video is ever recorded.\n• Progress photos stay inside the app and can be deleted.\n• Sensitive data and backups are encrypted.\n• Server sync is optional and off by default.\n• Your data is never used to train models.\n• You can export your data or delete your account at any time.')),
              ),
              actions: [FilledButton(onPressed: () => Navigator.pop(d), child: const Text('OK'))],
            ),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.description),
          title: Text(t(context, 'التراخيص', 'Licenses')),
          onTap: () => showLicensePage(context: context, applicationName: 'AME Smart Fitness AI', applicationVersion: '1.0.0'),
        ),
        ListTile(leading: const Icon(Icons.logout), title: Text(t(context, 'تسجيل الخروج', 'Sign out')), onTap: () {
          s.logout();
          Navigator.of(context).popUntil((r) => r.isFirst);
        }),
        ListTile(
          leading: const Icon(Icons.delete_forever, color: AmeColors.red),
          title: Text(t(context, 'حذف حسابي وبياناتي', 'Delete my account & data'), style: const TextStyle(color: AmeColors.red)),
          onTap: _deleteMe,
        ),
        const SizedBox(height: 24),
      ]),
    );
  }
}
