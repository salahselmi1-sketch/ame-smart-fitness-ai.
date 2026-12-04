import 'package:flutter/material.dart';
import '../../core/app_state.dart';
import '../../core/i18n.dart';
import '../../services/notification_service.dart';
import '../widgets/common.dart';

const reminderTypes = {
  'training': ['موعد التدريب', 'Training time'],
  'meal': ['موعد الوجبة', 'Meal time'],
  'water': ['شرب المياه', 'Drink water'],
  'rest': ['فترة راحة/حركة', 'Movement break'],
  'sleep': ['موعد النوم', 'Bedtime'],
  'weigh_in': ['تسجيل الوزن', 'Log weight'],
  'measurements': ['تسجيل القياسات', 'Log measurements'],
  'reassessment': ['إعادة التقييم', 'Reassessment'],
  'plan_update': ['تحديث الخطة', 'Plan update'],
  'rehab_session': ['جلسة التأهيل', 'Rehab session'],
  'specialist': ['موعد مع مختص', 'Specialist appointment'],
};

const weekdayLabels = ['الإثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد'];
const weekdayLabelsEn = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

class RemindersScreen extends StatefulWidget {
  const RemindersScreen({super.key});
  @override
  State<RemindersScreen> createState() => _RemindersScreenState();
}

class _RemindersScreenState extends State<RemindersScreen> {
  /// Notification id = reminder row id × 10 + weekday (0 = daily).
  Future<void> _schedule(Map<String, dynamic> r, int id) async {
    final d = Map<String, dynamic>.from(r);
    final ar = AppScope.read(context).locale.languageCode == 'ar';
    final title = 'AME • ${ar ? reminderTypes[d['type']]![0] : reminderTypes[d['type']]![1]}';
    final body = (d['note'] as String?)?.isNotEmpty == true ? d['note'] as String : (ar ? 'حان الوقت' : "It's time");
    final days = ((d['weekdays'] as List?) ?? const []).cast<int>();
    for (var w = 0; w <= 7; w++) {
      await NotificationService.cancel(id * 10 + w);
    }
    if (d['enabled'] == false) return;
    if (days.isEmpty) {
      await NotificationService.schedule(id * 10, title, body, d['hour'] as int, d['minute'] as int);
    } else {
      for (final w in days) {
        await NotificationService.schedule(id * 10 + w, title, body, d['hour'] as int, d['minute'] as int, weekday: w);
      }
    }
  }

  Future<void> _edit([Map<String, dynamic>? row]) async {
    final s = AppScope.read(context);
    final d = Map<String, dynamic>.from(row?['data'] as Map? ?? {'type': 'training', 'hour': 18, 'minute': 0, 'weekdays': <int>[], 'enabled': true, 'note': ''});
    final note = TextEditingController(text: d['note'] as String? ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (dc) => StatefulBuilder(
        builder: (dc, set) => AlertDialog(
          title: Text(t(dc, 'تنبيه', 'Reminder')),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              DropdownButtonFormField<String>(
                value: d['type'] as String,
                items: [for (final k in reminderTypes.keys) DropdownMenuItem(value: k, child: Text(opt(dc, reminderTypes, k)))],
                onChanged: (v) => set(() => d['type'] = v),
              ),
              ListTile(
                title: Text('${(d['hour'] as int).toString().padLeft(2, '0')}:${(d['minute'] as int).toString().padLeft(2, '0')}'),
                trailing: const Icon(Icons.access_time),
                onTap: () async {
                  final tm = await showTimePicker(context: dc, initialTime: TimeOfDay(hour: d['hour'] as int, minute: d['minute'] as int));
                  if (tm != null) {
                    set(() {
                      d['hour'] = tm.hour;
                      d['minute'] = tm.minute;
                    });
                  }
                },
              ),
              Wrap(spacing: 4, children: [
                for (var i = 1; i <= 7; i++)
                  FilterChip(
                    label: Text(isAr(dc) ? weekdayLabels[i - 1] : weekdayLabelsEn[i - 1]),
                    selected: (d['weekdays'] as List).contains(i),
                    onSelected: (v) => set(() {
                      final l = (d['weekdays'] as List).cast<int>().toSet();
                      v ? l.add(i) : l.remove(i);
                      d['weekdays'] = l.toList()..sort();
                    }),
                  ),
              ]),
              Text(t(dc, 'بدون اختيار أيام = يومياً', 'No days selected = daily'), style: Theme.of(dc).textTheme.bodySmall),
              TextField(controller: note, decoration: InputDecoration(labelText: t(dc, 'نص التنبيه', 'Message'))),
            ]),
          ),
          actions: [
            if (row != null)
              TextButton(
                onPressed: () async {
                  for (var w = 0; w <= 7; w++) {
                    await NotificationService.cancel((row['id'] as int) * 10 + w);
                  }
                  await s.db.deleteRow('reminders', row['id'] as int);
                  if (dc.mounted) Navigator.pop(dc, false);
                },
                child: Text(t(dc, 'حذف', 'Delete')),
              ),
            FilledButton(onPressed: () => Navigator.pop(dc, true), child: Text(t(dc, 'حفظ', 'Save'))),
          ],
        ),
      ),
    );
    if (ok == true) {
      d['note'] = note.text;
      if (row == null) {
        await NotificationService.requestPermission();
        final id = await s.db.insertJson('reminders', d, extra: {'user_id': s.uid, 'enabled': 1});
        await _schedule(d, id);
      } else {
        await s.db.updateJson('reminders', row['id'] as int, d);
        await _schedule(d, row['id'] as int);
      }
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(t(context, 'التنبيهات', 'Reminders'))),
      floatingActionButton: FloatingActionButton(onPressed: () => _edit(), child: const Icon(Icons.add_alarm)),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: s.db.jsonRows('reminders', where: 'user_id=?', args: [s.uid]),
        builder: (c, snap) {
          final l = snap.data ?? [];
          if (l.isEmpty) {
            return emptyState(context, 'لا توجد تنبيهات. التنبيهات تعمل محلياً دون إنترنت.', 'No reminders. Reminders work locally without internet.',
                icon: Icons.alarm);
          }
          return ListView(children: [
            for (final r in l)
              () {
                final d = Map<String, dynamic>.from(r['data'] as Map);
                final days = ((d['weekdays'] as List?) ?? const []).cast<int>();
                return SwitchListTile(
                  value: d['enabled'] != false,
                  onChanged: (v) async {
                    d['enabled'] = v;
                    await s.db.updateJson('reminders', r['id'] as int, d);
                    await _schedule(d, r['id'] as int);
                    setState(() {});
                  },
                  title: Text('${opt(context, reminderTypes, d['type'] as String)} • ${(d['hour'] as int).toString().padLeft(2, '0')}:${(d['minute'] as int).toString().padLeft(2, '0')}'),
                  subtitle: Text(days.isEmpty
                      ? t(context, 'يومياً', 'Daily')
                      : days.map((w) => isAr(context) ? weekdayLabels[w - 1] : weekdayLabelsEn[w - 1]).join('، ')),
                  secondary: IconButton(icon: const Icon(Icons.edit), onPressed: () => _edit(r)),
                );
              }(),
          ]);
        },
      ),
    );
  }
}
