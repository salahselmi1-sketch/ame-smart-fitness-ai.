import 'package:flutter/material.dart';
import '../../core/app_state.dart';
import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../../engines/admin_engine.dart';
import '../widgets/common.dart';

class _Brand extends StatelessWidget {
  const _Brand();
  @override
  Widget build(BuildContext context) => Column(children: [
        Container(
          width: 84,
          height: 84,
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(colors: [AmeColors.green, AmeColors.navy2]),
          ),
          child: const Icon(Icons.fitness_center, size: 44, color: Colors.white),
        ),
        const SizedBox(height: 12),
        Text('AME Smart Fitness AI', style: Theme.of(context).textTheme.headlineSmall),
        Text(t(context, 'التدريب والتغذية والتأهيل بالذكاء الاصطناعي', 'AI training, nutrition & rehabilitation'),
            style: Theme.of(context).textTheme.bodySmall),
      ]);
}

/// First run: create the system owner (Super Admin).
class OwnerSetupScreen extends StatefulWidget {
  const OwnerSetupScreen({super.key});
  @override
  State<OwnerSetupScreen> createState() => _OwnerSetupScreenState();
}

class _OwnerSetupScreenState extends State<OwnerSetupScreen> {
  final name = TextEditingController();
  final p1 = TextEditingController();
  final p2 = TextEditingController();
  bool busy = false;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return Scaffold(
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.all(20), children: [
          const SizedBox(height: 20),
          const _Brand(),
          const SizedBox(height: 18),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            ChoiceChip(label: const Text('العربية'), selected: s.locale.languageCode == 'ar', onSelected: (_) => s.setLocale('ar')),
            const SizedBox(width: 8),
            ChoiceChip(label: const Text('English'), selected: s.locale.languageCode == 'en', onSelected: (_) => s.setLocale('en')),
          ]),
          const SizedBox(height: 18),
          Text(t(context, 'إعداد مالك النظام (Super Admin)', 'Set up the system owner (Super Admin)'),
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Text(t(context, 'هذا الحساب يملك كامل الصلاحيات: المحتوى، قواعد الاستنتاج، الصلاحيات وإعدادات الذكاء الاصطناعي.',
              'This account controls everything: content, inference rules, permissions and AI settings.')),
          const SizedBox(height: 12),
          TextField(controller: name, decoration: InputDecoration(labelText: t(context, 'الاسم', 'Name'))),
          const SizedBox(height: 8),
          TextField(controller: p1, obscureText: true, decoration: InputDecoration(labelText: t(context, 'كلمة المرور (8 أحرف على الأقل)', 'Password (min 8 chars)'))),
          const SizedBox(height: 8),
          TextField(controller: p2, obscureText: true, decoration: InputDecoration(labelText: t(context, 'تأكيد كلمة المرور', 'Confirm password'))),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: busy
                ? null
                : () async {
                    if (name.text.trim().isEmpty || p1.text.length < 8 || p1.text != p2.text) {
                      toast(context, t(context, 'تحقق من الاسم وكلمة المرور', 'Check name and password'));
                      return;
                    }
                    setState(() => busy = true);
                    final id = await s.db.addUser(name.text.trim(), Role.superAdmin.name, Pbkdf2.hashSecret(p1.text));
                    await s.db.audit('system', 'owner_created', 'user/$id');
                    await s.login(id, p1.text);
                    if (mounted) setState(() => busy = false);
                  },
            child: busy ? const CircularProgressIndicator() : Text(t(context, 'إنشاء الحساب', 'Create account')),
          ),
        ]),
      ),
    );
  }
}

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  List<Map<String, Object?>> users = [];
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final u = await AppScope.read(context).db.users();
    setState(() => users = u.where((x) => x['active'] == 1).toList());
  }

  String roleLabel(BuildContext c, String r) {
    const m = {
      'superAdmin': ['مالك النظام', 'Owner'],
      'admin': ['مدير النظام', 'Admin'],
      'coach': ['مدرب رياضي', 'Coach'],
      'occupationalTherapist': ['معالج وظيفي', 'Occupational therapist'],
      'physiotherapist': ['معالج طبيعي', 'Physiotherapist'],
      'dietitian': ['أخصائي تغذية', 'Dietitian'],
      'user': ['مستخدم', 'User'],
    };
    return opt(c, m, r);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return Scaffold(
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.all(20), children: [
          const SizedBox(height: 20),
          const _Brand(),
          const SizedBox(height: 20),
          Text(t(context, 'اختر الحساب', 'Choose account'), style: Theme.of(context).textTheme.titleMedium),
          for (final u in users)
            Card(
              child: ListTile(
                leading: const CircleAvatar(child: Icon(Icons.person)),
                title: Text(u['name'] as String),
                subtitle: Text(roleLabel(context, u['role'] as String)),
                onTap: () async {
                  final hasSecret = (u['secret_hash'] as String?)?.isNotEmpty == true;
                  final secret = hasSecret
                      ? await promptText(context, t(context, 'كلمة المرور / الرمز', 'Password / PIN'), obscure: true)
                      : '';
                  if (secret == null) return;
                  final err = await s.login(u['id'] as int, secret);
                  if (err != null && context.mounted) toast(context, t(context, 'بيانات الدخول غير صحيحة', 'Invalid credentials'));
                },
              ),
            ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            icon: const Icon(Icons.person_add),
            label: Text(t(context, 'إنشاء ملف مستخدم محلي', 'Create local user profile')),
            onPressed: () async {
              final n = await promptText(context, t(context, 'الاسم', 'Name'));
              if (n == null || n.trim().isEmpty) return;
              if (!context.mounted) return;
              final pin = await promptText(context, t(context, 'رمز سري (اختياري، 4 أرقام أو أكثر)', 'PIN (optional, 4+ digits)'), obscure: true);
              final hash = (pin != null && pin.length >= 4) ? Pbkdf2.hashSecret(pin) : null;
              final id = await s.db.addUser(n.trim(), Role.user.name, hash);
              await s.db.audit('self', 'user_created', 'user/$id');
              await s.login(id, pin ?? '');
            },
          ),
        ]),
      ),
    );
  }
}
