// Ramadan mode: prayer-time-aware training windows, iftar/suhoor meal plan,
// hydration schedule and reminders. Location stays on the device.
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import '../../core/app_state.dart';
import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../../engines/nutrition_engine.dart';
import '../../engines/ramadan_engine.dart';
import '../../services/notification_service.dart';
import '../widgets/common.dart';
import 'nutrition_screens.dart';
import 'plan_screen.dart';

const windowLabels = {
  'pre_iftar': ['قبل الإفطار (خفيف)', 'Before iftar (light)'],
  'post_iftar': ['بعد الإفطار بساعتين (الأفضل)', '2 h after iftar (best)'],
  'post_taraweeh': ['بعد التراويح', 'After taraweeh'],
};
const typeLabels = {
  'low_intensity_cardio': ['مشي/دراجة خفيفة', 'Easy walk/cycle'],
  'mobility': ['حركية وإطالة', 'Mobility'],
  'technique': ['تكنيك بأوزان خفيفة', 'Light technique'],
  'strength': ['قوة', 'Strength'],
  'cardio': ['تحمل', 'Cardio'],
};
const flagLabels = {...ramadanRiskLabels, 'age_65_plus': ['العمر 65 سنة أو أكثر', 'Age 65+']};

String _hm(double? h) => PrayerTimes.hhmm(h) ?? '—';

class RamadanScreen extends StatefulWidget {
  const RamadanScreen({super.key});
  @override
  State<RamadanScreen> createState() => _RamadanScreenState();
}

class _RamadanScreenState extends State<RamadanScreen> {
  late Map<String, dynamic> cfg;
  bool locating = false;

  @override
  void initState() {
    super.initState();
    cfg = Map<String, dynamic>.from(AppScope.read(context).ramadan);
    cfg['adjust'] = Map<String, dynamic>.from((cfg['adjust'] as Map?) ?? {});
    cfg['risk'] = List<String>.from((cfg['risk'] as List?) ?? const []);
    cfg['not_fasting'] = List<String>.from((cfg['not_fasting'] as List?) ?? const []);
  }

  Future<void> _save() async {
    await AppScope.read(context).saveRamadan(cfg);
    setState(() {});
  }

  String get _todayKey => DateTime.now().toIso8601String().substring(0, 10);

  Future<void> _gps() async {
    setState(() => locating = true);
    try {
      var p = await Geolocator.checkPermission();
      if (p == LocationPermission.denied) p = await Geolocator.requestPermission();
      if (p == LocationPermission.denied || p == LocationPermission.deniedForever) {
        if (mounted) toast(context, t(context, 'لم يتم منح إذن الموقع — اختر مدينة من القائمة.', 'Location denied — pick a city instead.'));
        return;
      }
      final pos = await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.low));
      cfg
        ..['lat'] = (pos.latitude * 10000).roundToDouble() / 10000
        ..['lng'] = (pos.longitude * 10000).roundToDouble() / 10000
        ..['city'] = 'gps';
      await _save();
    } catch (e) {
      if (mounted) toast(context, '${t(context, 'تعذر تحديد الموقع', 'Could not get location')}: $e');
    } finally {
      if (mounted) setState(() => locating = false);
    }
  }

  Future<void> _scheduleReminders() async {
    final s = AppScope.read(context);
    final start = DateTime.tryParse(cfg['start'] as String? ?? '');
    if (start == null || cfg['lat'] == null) return;
    await NotificationService.requestPermission();
    final len = (cfg['length'] as num?)?.toInt() ?? 30;
    final ar = s.locale.languageCode == 'ar';
    for (var i = 0; i < 31 * 10; i++) {
      await NotificationService.cancel(900000 + i);
    }
    var n = 0;
    for (var d = 0; d < len; d++) {
      final day = DateTime(start.year, start.month, start.day).add(Duration(days: d));
      final pt = s.prayerTimesFor(day);
      if (pt == null || pt['fajr'] == null || pt['maghrib'] == null) continue;
      final plan = await s.ramadanPlanFor(day);
      final fajr = PrayerTimes.at(day, pt['fajr'])!, maghrib = PrayerTimes.at(day, pt['maghrib'])!;
      final items = <(int, DateTime, String, String)>[
        (1, fajr.subtract(const Duration(minutes: 60)), ar ? 'السحور' : 'Suhoor',
            ar ? 'وقت السحور: بروتين + كربوهيدرات بطيئة + ماء. الفجر ${_hm(pt['fajr'])}' : 'Suhoor time: protein, slow carbs, water. Fajr ${_hm(pt['fajr'])}'),
        (2, maghrib.add(const Duration(minutes: 60)), ar ? 'اشرب الماء' : 'Drink water',
            ar ? 'وزّع الماء: كوب كل ساعة حتى النوم.' : 'Spread water: a glass every hour until bed.'),
      ];
      final w = (plan?['windows'] as List?)?.cast<Map>().where((x) => x['id'] == 'post_iftar');
      if (w != null && w.isNotEmpty) {
        items.add((3, PrayerTimes.at(day, (w.first['start'] as num).toDouble())!, ar ? 'وقت التمرين' : 'Training time',
            ar ? 'أفضل وقت للتمرين اليوم، شدة حتى RPE ${w.first['rpe_cap']}.' : 'Best training time today, up to RPE ${w.first['rpe_cap']}.'));
      }
      for (final (k, at, title, body) in items) {
        if (await NotificationService.scheduleAt(900000 + d * 10 + k, 'AME • $title', body, at)) n++;
      }
    }
    await s.db.audit(s.actor, 'ramadan_reminders', 'notifications', after: '$n');
    if (mounted) toast(context, '${t(context, 'تمت جدولة', 'Scheduled')} $n ${t(context, 'تنبيهاً', 'reminders')}');
  }

  Future<void> _mealPlan() async {
    final s = AppScope.read(context);
    final tg = await s.targets();
    if (tg == null) return;
    final w = NutritionEngine(s.foods).buildWeek(
      target: Nutrients((tg['kcal'] as num).toDouble(), (tg['protein'] as num).toDouble(), (tg['carb'] as num).toDouble(), (tg['fat'] as num).toDouble()),
      allergies: ((s.profile?['allergies'] as List?) ?? const []).cast<String>().toSet(),
      excluded: ((s.profile?['excluded_foods'] as List?) ?? const []).cast<String>().toSet(),
      ramadan: true,
      localDishes: cfg['local_dishes'] != false,
    );
    w['created'] = DateTime.now().toIso8601String();
    await s.db.savePlan(s.uid, 'nutrition', w);
    await s.db.audit(s.actor, 'ramadan_meal_plan', 'plan');
    if (mounted) Navigator.of(context).push(MaterialPageRoute(builder: (_) => const NutritionScreen()));
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final day = s.ramadanDay();
    final hasLoc = cfg['lat'] != null;
    return Scaffold(
      appBar: AppBar(title: Text(t(context, 'وضع رمضان', 'Ramadan mode'))),
      body: ListView(padding: const EdgeInsets.only(bottom: 32), children: [
        SwitchListTile(
          value: cfg['active'] == true,
          title: Text(t(context, 'تفعيل وضع رمضان', 'Enable Ramadan mode')),
          subtitle: Text(day != null
              ? '${t(context, 'اليوم', 'Day')} $day / ${cfg['length'] ?? 30}'
              : t(context, 'غير جارٍ حالياً — حدّد تاريخ البداية', 'Not in progress — set the start date')),
          onChanged: (v) {
            cfg['active'] = v;
            _save();
          },
        ),
        ListTile(
          leading: const Icon(Icons.event),
          title: Text(t(context, 'أول يوم صيام', 'First fasting day')),
          subtitle: Text('${cfg['start'] ?? '—'} • ${cfg['length'] ?? 30} ${t(context, 'يوماً', 'days')}'),
          trailing: SegmentedButton<int>(
            segments: const [ButtonSegment(value: 29, label: Text('29')), ButtonSegment(value: 30, label: Text('30'))],
            selected: {(cfg['length'] as num?)?.toInt() ?? 30},
            onSelectionChanged: (v) {
              cfg['length'] = v.first;
              _save();
            },
          ),
          onTap: () async {
            final d = await showDatePicker(
                context: context,
                initialDate: DateTime.tryParse(cfg['start'] as String? ?? '') ?? DateTime.now(),
                firstDate: DateTime(2026),
                lastDate: DateTime(2035));
            if (d != null) {
              cfg['start'] = d.toIso8601String().substring(0, 10);
              await _save();
            }
          },
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(t(context, 'أدخل التاريخ حسب إعلان بداية الشهر في بلدك.', 'Enter the date announced for your country.'),
              style: Theme.of(context).textTheme.bodySmall),
        ),
        SectionCard(
          title: t(context, 'الموقع وطريقة الحساب', 'Location & method'),
          icon: Icons.place,
          child: Column(children: [
            DropdownButtonFormField<String>(
              value: cityPresets.containsKey(cfg['city']) ? cfg['city'] as String : null,
              hint: Text(cfg['city'] == 'gps' ? '${t(context, 'موقعي', 'My location')} (${cfg['lat']}, ${cfg['lng']})' : t(context, 'اختر المدينة', 'Choose city')),
              items: [
                for (final e in cityPresets.entries) DropdownMenuItem(value: e.key, child: Text(isAr(context) ? e.value.$1 : e.value.$2)),
              ],
              onChanged: (v) {
                final c = cityPresets[v]!;
                cfg
                  ..['city'] = v
                  ..['lat'] = c.$3
                  ..['lng'] = c.$4;
                _save();
              },
            ),
            TextButton.icon(
              onPressed: locating ? null : _gps,
              icon: const Icon(Icons.my_location),
              label: Text(t(context, 'استخدام موقعي الحالي (يبقى على الهاتف)', 'Use my location (stays on the phone)')),
            ),
            DropdownButtonFormField<String>(
              value: cfg['method'] as String? ?? 'umm_al_qura',
              decoration: InputDecoration(labelText: t(context, 'طريقة الحساب', 'Calculation method')),
              items: [for (final k in prayerMethods.keys) DropdownMenuItem(value: k, child: Text(opt(context, prayerMethodLabels, k)))],
              onChanged: (v) {
                cfg['method'] = v;
                _save();
              },
            ),
            const SizedBox(height: 8),
            Text(t(context, 'تعديل بالدقائق لمطابقة تقويم الأوقاف أو مسجدك:', 'Minute adjustments to match your local calendar / mosque:'),
                style: Theme.of(context).textTheme.bodySmall),
            for (final (k, ar, en) in [('fajr', 'الفجر (الإمساك)', 'Fajr'), ('maghrib', 'المغرب (الإفطار)', 'Maghrib'), ('isha', 'العشاء', 'Isha')])
              Row(children: [
                Expanded(child: Text(t(context, ar, en))),
                IconButton(
                    onPressed: () {
                      cfg['adjust'][k] = ((cfg['adjust'][k] as num?)?.toInt() ?? 0) - 1;
                      _save();
                    },
                    icon: const Icon(Icons.remove)),
                Text('${(cfg['adjust'][k] as num?)?.toInt() ?? 0}'),
                IconButton(
                    onPressed: () {
                      cfg['adjust'][k] = ((cfg['adjust'][k] as num?)?.toInt() ?? 0) + 1;
                      _save();
                    },
                    icon: const Icon(Icons.add)),
              ]),
          ]),
        ),
        SectionCard(
          title: t(context, 'فحص صحي قبل الصيام مع التدريب', 'Health check for fasting & training'),
          icon: Icons.health_and_safety,
          child: Column(children: [
            for (final k in ramadanRiskLabels.keys)
              CheckboxListTile(
                dense: true,
                value: (cfg['risk'] as List).contains(k),
                title: Text(opt(context, ramadanRiskLabels, k)),
                onChanged: (v) {
                  v == true ? (cfg['risk'] as List).add(k) : (cfg['risk'] as List).remove(k);
                  _save();
                },
              ),
          ]),
        ),
        SwitchListTile(
          value: cfg['local_dishes'] != false,
          title: Text(t(context, 'أطباق شعبية في الإفطار', 'Traditional dishes at iftar')),
          onChanged: (v) {
            cfg['local_dishes'] = v;
            _save();
          },
        ),
        if (!hasLoc)
          const Disclaimer(ar: 'اختر مدينتك لعرض أوقات الإفطار والسحور وخطة اليوم.', en: 'Choose your city to see iftar/suhoor times and today\'s plan.')
        else
          _today(context, s),
      ]),
    );
  }

  Widget _today(BuildContext context, AppState s) {
    final fasting = !(cfg['not_fasting'] as List).contains(_todayKey);
    return FutureBuilder<Map<String, dynamic>?>(
      future: s.ramadanPlanFor(DateTime.now(), fasting: fasting),
      builder: (c, snap) {
        final p = snap.data;
        if (snap.connectionState != ConnectionState.done) return const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator()));
        if (p == null) {
          return const Disclaimer(
              ar: 'تعذر الحساب: أكمل الملف الشخصي (الوزن والطول والعمر)، أو أن الموقع في خط عرض لا تُحدَّد فيه الأوقات فلكياً — استخدم التعديل اليدوي.',
              en: 'Cannot compute: complete your profile, or your latitude has no astronomical solution — use manual adjustments.');
        }
        final pt = Map<String, double?>.from(p['prayer_times'] as Map);
        final windows = (p['windows'] as List).cast<Map<String, dynamic>>();
        final hyd = p['hydration'] as Map?;
        final meals = p['meals'] as Map?;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: StatGrid(children: [
              StatTile(label: t(context, 'الإمساك', 'Imsak'), value: _hm(pt['fajr'] == null ? null : pt['fajr']! - 10 / 60)),
              StatTile(label: t(context, 'الفجر', 'Fajr'), value: _hm(pt['fajr'])),
              StatTile(label: t(context, 'المغرب (الإفطار)', 'Maghrib (iftar)'), value: _hm(pt['maghrib']), color: AmeColors.amber),
              StatTile(label: t(context, 'العشاء', 'Isha'), value: _hm(pt['isha']),
                  sub: p['fasting_hours'] == null ? null : '${t(context, 'ساعات الصيام', 'Fasting hours')} ${p['fasting_hours']}'),
            ]),
          ),
          SwitchListTile(
            value: fasting,
            title: Text(t(context, 'صائم اليوم', 'Fasting today')),
            subtitle: Text(t(context, 'إن لم تكن صائماً اليوم تعود الخطة العادية.', 'If not fasting today, the normal plan applies.')),
            onChanged: (v) {
              final l = cfg['not_fasting'] as List;
              v ? l.remove(_todayKey) : l.add(_todayKey);
              _save();
            },
          ),
          if (p['consult_doctor'] == true)
            Disclaimer(
                ar: 'لديك عوامل تستدعي استشارة طبيبك قبل الجمع بين الصيام والتمرين (${(p['flags'] as List).map((f) => opt(context, flagLabels, f)).join('، ')}). اقتصرنا على تمرين خفيف بعد الإفطار.',
                en: 'You have factors that need your doctor\'s advice before combining fasting and training. Only light post-iftar training is suggested.'),
          if (fasting) ...[
            SectionCard(
              title: t(context, 'أوقات التمرين المقترحة اليوم', "Today's training windows"),
              icon: Icons.fitness_center,
              child: Column(children: [
                for (final w in windows)
                  ListTile(
                    dense: true,
                    leading: Icon(w['id'] == p['recommended'] ? Icons.star : Icons.schedule, color: w['id'] == p['recommended'] ? AmeColors.green : null),
                    title: Text('${opt(context, windowLabels, w['id'] as String)}: ${_hm(w['start'] as double)}–${_hm(w['end'] as double)}'),
                    subtitle: Text('RPE ≤ ${w['rpe_cap']} • ≤ ${w['max_min']} ${t(context, 'دقيقة', 'min')} • ${(w['types'] as List).map((x) => opt(context, typeLabels, x as String)).join('، ')}'),
                  ),
                Text(
                    t(context, 'خلال رمضان: المجموعات −20%، ولا تمارين عالية الشدة (HIIT) أثناء الصيام.', 'During Ramadan: sets −20 %, no HIIT while fasting.'),
                    style: Theme.of(context).textTheme.bodySmall),
                TextButton(
                    onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PlanScreen())),
                    child: Text(t(context, 'افتح خطة التدريب', 'Open training plan'))),
              ]),
            ),
            if (meals != null)
              SectionCard(
                title: t(context, 'الوجبات', 'Meals'),
                icon: Icons.restaurant,
                child: Column(children: [
                  ListTile(
                      dense: true,
                      leading: const Icon(Icons.nightlight),
                      title: Text('${t(context, 'الإفطار', 'Iftar')} ${_hm((meals['iftar'] as Map)['time'] as double)} • 40%'),
                      subtitle: Text(t(context, 'ابدأ بالماء وحبات تمر، ثم شوربة، ثم الوجبة الرئيسية بعد الصلاة.', 'Start with water and dates, then soup, then the main meal after prayer.'))),
                  ListTile(
                      dense: true,
                      leading: const Icon(Icons.local_cafe),
                      title: Text('${t(context, 'وجبة بعد التراويح', 'After taraweeh')} ${_hm((meals['post_taraweeh_snack'] as Map)['time'] as double)} • 20%')),
                  ListTile(
                      dense: true,
                      leading: const Icon(Icons.wb_twilight),
                      title: Text('${t(context, 'السحور', 'Suhoor')} ${_hm((meals['suhoor'] as Map)['time'] as double)} • 40%'),
                      subtitle: Text(
                          '${t(context, 'توقف عن الأكل', 'Stop eating')} ${_hm((meals['suhoor'] as Map)['stop_eating'] as double)} • ${t(context, 'بروتين + شوفان/خبز أسمر + خيار', 'protein + oats/wholewheat + cucumber')}')),
                  FilledButton.icon(onPressed: _mealPlan, icon: const Icon(Icons.auto_awesome), label: Text(t(context, 'إنشاء جدول رمضان الغذائي', 'Generate Ramadan meal plan'))),
                ]),
              ),
            if (hyd != null)
              SectionCard(
                title: t(context, 'جدول الماء', 'Water schedule'),
                icon: Icons.water_drop,
                trailing: Text('${(hyd['total_ml'] as num).round()} / ${(hyd['target_ml'] as num).round()} ml'),
                child: Column(children: [
                  for (final x in (hyd['schedule'] as List))
                    ListTile(
                      dense: true,
                      title: Text('${_hm((x['time'] as num).toDouble())} — ${(x['ml'] as num).round()} ml'),
                      trailing: IconButton(
                        icon: const Icon(Icons.add_circle_outline, color: AmeColors.green),
                        tooltip: t(context, 'سجّل', 'Log'),
                        onPressed: () async {
                          await s.db.addRecord(s.uid, 'water', {'ml': (x['ml'] as num).round(), 'ramadan': true});
                          if (context.mounted) toast(context, t(context, 'تم التسجيل', 'Logged'));
                        },
                      ),
                    ),
                  if ((hyd['covered_pct'] as num? ?? 100) < 95)
                    Text(t(context, 'لا يمكن تغطية كامل الاحتياج دون تجاوز لتر في الساعة؛ أكثر من الخضار والفاكهة الغنية بالماء.',
                        'Full need cannot be covered without exceeding 1 L/hour; add water-rich vegetables and fruit.'),
                        style: const TextStyle(color: AmeColors.amber)),
                ]),
              ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: OutlinedButton.icon(
                  onPressed: _scheduleReminders,
                  icon: const Icon(Icons.notifications_active),
                  label: Text(t(context, 'جدولة تنبيهات السحور والماء والتمرين لكل الشهر', 'Schedule suhoor, water & training reminders for the month'))),
            ),
          ],
          const Disclaimer(
              ar: 'أوقف التمرين فوراً عند الدوار أو التعرق البارد أو الرجفة أو الصداع الشديد. إرشادات تدريبية عامة لا تغني عن رأي الطبيب، خصوصاً لمرضى السكري والحوامل.',
              en: 'Stop immediately with dizziness, cold sweat, shaking or severe headache. General training guidance, not a substitute for medical advice — especially for diabetes and pregnancy.'),
        ]);
      },
    );
  }
}
