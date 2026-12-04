// Managed directory of specialists, clubs, centres and suppliers.
// Appointment requests are messages only — never shown as confirmed bookings.
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/app_state.dart';
import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../../engines/admin_engine.dart';
import '../widgets/common.dart';

const contactTypes = {
  'coach': ['مدرب رياضي', 'Coach'],
  'ot': ['أخصائي علاج وظيفي', 'Occupational therapist'],
  'pt': ['أخصائي علاج طبيعي', 'Physiotherapist'],
  'dietitian': ['أخصائي تغذية', 'Dietitian'],
  'doctor': ['طبيب', 'Doctor'],
  'gym': ['نادٍ رياضي', 'Gym'],
  'rehab_center': ['مركز تأهيل', 'Rehab centre'],
  'equipment_store': ['متجر معدات رياضية', 'Equipment store'],
  'manufacturer': ['شركة تصنيع/استيراد معدات', 'Manufacturer / importer'],
  'distributor': ['موزع منتجات رياضية', 'Distributor'],
};

class DirectoryScreen extends StatefulWidget {
  const DirectoryScreen({super.key});
  @override
  State<DirectoryScreen> createState() => _DirectoryScreenState();
}

class _DirectoryScreenState extends State<DirectoryScreen> {
  String? type;
  String q = '';

  Future<void> _edit([Map<String, dynamic>? row]) async {
    final s = AppScope.read(context);
    final d = Map<String, dynamic>.from(row?['data'] as Map? ?? {'type': 'coach'});
    final fields = ['name', 'specialty', 'location', 'phone', 'whatsapp', 'social', 'hours', 'services', 'booking_url'];
    final labels = {
      'name': ['الاسم', 'Name'], 'specialty': ['التخصص', 'Specialty'], 'location': ['الموقع', 'Location'],
      'phone': ['الهاتف', 'Phone'], 'whatsapp': ['واتساب (رقم دولي)', 'WhatsApp (intl. number)'],
      'social': ['وسائل التواصل', 'Social media'], 'hours': ['ساعات العمل', 'Working hours'],
      'services': ['الخدمات', 'Services'], 'booking_url': ['رابط نظام حجز (إن وجد)', 'Booking system URL (if any)'],
    };
    final c = {for (final f in fields) f: TextEditingController(text: d[f]?.toString() ?? '')};
    final ok = await showDialog<bool>(
      context: context,
      builder: (dc) => StatefulBuilder(
        builder: (dc, set) => AlertDialog(
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              DropdownButtonFormField<String>(
                value: d['type'] as String,
                items: [for (final k in contactTypes.keys) DropdownMenuItem(value: k, child: Text(opt(dc, contactTypes, k)))],
                onChanged: (v) => set(() => d['type'] = v),
              ),
              for (final f in fields) TextField(controller: c[f], decoration: InputDecoration(labelText: opt(dc, labels, f))),
            ]),
          ),
          actions: [
            if (row != null)
              TextButton(
                  onPressed: () async {
                    await s.db.deleteRow('contacts', row['id'] as int);
                    await s.db.audit(s.actor, 'contact_deleted', 'contacts/${row['id']}');
                    if (dc.mounted) Navigator.pop(dc, false);
                  },
                  child: Text(t(dc, 'حذف', 'Delete'))),
            FilledButton(onPressed: () => Navigator.pop(dc, true), child: Text(t(dc, 'حفظ', 'Save'))),
          ],
        ),
      ),
    );
    if (ok == true) {
      for (final f in fields) {
        d[f] = c[f]!.text.trim();
      }
      if ((d['name'] as String).isEmpty) return;
      if (row == null) {
        await s.db.insertJson('contacts', d);
      } else {
        await s.db.updateJson('contacts', row['id'] as int, d);
      }
      await s.db.audit(s.actor, 'contact_saved', 'contacts', after: d['name'] as String);
    }
    setState(() {});
  }

  Future<void> _requestAppointment(Map<String, dynamic> d) async {
    final s = AppScope.read(context);
    final msg = s.locale.languageCode == 'ar'
        ? 'مرحباً، أود طلب موعد. الاسم: ${s.profile?['name'] ?? ''}. (طلب مرسل من تطبيق AME Smart Fitness AI)'
        : 'Hello, I would like to request an appointment. Name: ${s.profile?['name'] ?? ''}. (Sent from AME Smart Fitness AI)';
    final wa = (d['whatsapp'] as String? ?? '').replaceAll(RegExp(r'[^0-9]'), '');
    final booking = d['booking_url'] as String? ?? '';
    Uri? uri;
    if (booking.startsWith('https://')) {
      uri = Uri.parse(booking);
    } else if (wa.isNotEmpty) {
      uri = Uri.parse('https://wa.me/$wa?text=${Uri.encodeComponent(msg)}');
    } else if ((d['phone'] as String? ?? '').isNotEmpty) {
      uri = Uri(scheme: 'sms', path: d['phone'] as String, queryParameters: {'body': msg});
    }
    if (uri == null) {
      toast(context, t(context, 'لا توجد وسيلة تواصل', 'No contact method'));
      return;
    }
    await launchUrl(uri, mode: LaunchMode.externalApplication);
    await s.db.addRecord(s.uid, 'appointment_request', {'contact': d['name'], 'via': uri.scheme, 'status': 'requested_not_confirmed'});
    if (mounted) {
      toast(context, t(context, 'تم إرسال طلب موعد. لا يُعتبر الحجز مؤكداً حتى يؤكده المختص.', 'Request sent. The booking is not confirmed until the provider confirms it.'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final canEdit = s.can(Perm.manageDirectory);
    return Scaffold(
      appBar: AppBar(title: Text(t(context, 'الاتصال بالمختصين', 'Specialists & services'))),
      floatingActionButton: canEdit ? FloatingActionButton(onPressed: () => _edit(), child: const Icon(Icons.person_add)) : null,
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: s.db.jsonRows('contacts'),
        builder: (c, snap) {
          final l = (snap.data ?? []).where((r) {
            final d = r['data'] as Map;
            if (type != null && d['type'] != type) return false;
            if (q.isNotEmpty && !'${d['name']} ${d['specialty']} ${d['location']}'.toLowerCase().contains(q.toLowerCase())) return false;
            return true;
          }).toList();
          return ListView(padding: const EdgeInsets.only(bottom: 90), children: [
            Padding(
              padding: const EdgeInsets.all(8),
              child: TextField(decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: t(context, 'بحث', 'Search')), onChanged: (v) => setState(() => q = v)),
            ),
            SizedBox(
              height: 48,
              child: ListView(scrollDirection: Axis.horizontal, children: [
                Padding(padding: const EdgeInsets.all(4), child: ChoiceChip(label: Text(t(context, 'الكل', 'All')), selected: type == null, onSelected: (_) => setState(() => type = null))),
                for (final k in contactTypes.keys)
                  Padding(padding: const EdgeInsets.all(4), child: ChoiceChip(label: Text(opt(context, contactTypes, k)), selected: type == k, onSelected: (_) => setState(() => type = k))),
              ]),
            ),
            if (l.isEmpty)
              emptyState(context, canEdit ? 'الدليل فارغ. أضف جهات الاتصال.' : 'الدليل فارغ. يضيف المشرف جهات الاتصال.',
                  canEdit ? 'Directory is empty. Add contacts.' : 'Directory is empty. The administrator adds contacts.'),
            for (final r in l)
              () {
                final d = Map<String, dynamic>.from(r['data'] as Map);
                return Card(
                  child: ExpansionTile(
                    leading: const Icon(Icons.badge, color: AmeColors.green),
                    title: Text(d['name'] as String),
                    subtitle: Text('${opt(context, contactTypes, d['type'] as String)} • ${d['specialty'] ?? ''}'),
                    children: [
                      for (final k in ['location', 'hours', 'services', 'social'])
                        if ((d[k] as String? ?? '').isNotEmpty) ListTile(dense: true, title: Text(d[k] as String)),
                      Wrap(spacing: 8, children: [
                        if ((d['phone'] as String? ?? '').isNotEmpty)
                          FilledButton.tonalIcon(onPressed: () => launchUrl(Uri(scheme: 'tel', path: d['phone'] as String)), icon: const Icon(Icons.call), label: Text(t(context, 'اتصال', 'Call'))),
                        if ((d['whatsapp'] as String? ?? '').isNotEmpty)
                          FilledButton.tonalIcon(
                              onPressed: () => launchUrl(Uri.parse('https://wa.me/${(d['whatsapp'] as String).replaceAll(RegExp(r'[^0-9]'), '')}'), mode: LaunchMode.externalApplication),
                              icon: const Icon(Icons.chat),
                              label: const Text('WhatsApp')),
                        OutlinedButton.icon(onPressed: () => _requestAppointment(d), icon: const Icon(Icons.event), label: Text(t(context, 'طلب موعد', 'Request appointment'))),
                        if (canEdit) IconButton(onPressed: () => _edit(r), icon: const Icon(Icons.edit)),
                      ]),
                      const SizedBox(height: 8),
                    ],
                  ),
                );
              }(),
          ]);
        },
      ),
    );
  }
}
