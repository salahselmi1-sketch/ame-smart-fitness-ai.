import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../../core/app_state.dart';
import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../../engines/admin_engine.dart';
import '../../engines/nutrition_engine.dart';
import '../../services/food_vision_service.dart';
import '../widgets/common.dart';

const mealLabels = {
  'breakfast': ['الفطور', 'Breakfast'],
  'lunch': ['الغداء', 'Lunch'],
  'dinner': ['العشاء', 'Dinner'],
  'snack': ['وجبة خفيفة', 'Snack'],
  'iftar': ['الإفطار (رمضان)', 'Iftar'],
  'post_taraweeh_snack': ['بعد التراويح', 'After taraweeh'],
  'suhoor': ['السحور', 'Suhoor'],
};

const allergenLabels = {
  'gluten': ['الجلوتين', 'Gluten'], 'dairy': ['الألبان', 'Dairy'], 'egg': ['البيض', 'Egg'],
  'nuts': ['المكسرات', 'Nuts'], 'peanut': ['الفول السوداني', 'Peanut'], 'fish': ['السمك', 'Fish'],
  'sesame': ['السمسم', 'Sesame'], 'soy': ['الصويا', 'Soy'], 'shellfish': ['المحار', 'Shellfish'],
};

class NutritionScreen extends StatefulWidget {
  const NutritionScreen({super.key});
  @override
  State<NutritionScreen> createState() => _NutritionScreenState();
}

class _NutritionScreenState extends State<NutritionScreen> {
  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 5,
      child: Scaffold(
        appBar: AppBar(
          title: Text(t(context, 'التغذية', 'Nutrition')),
          bottom: TabBar(isScrollable: true, tabs: [
            Tab(text: t(context, 'اليوم', 'Today')),
            Tab(text: t(context, 'الجدول الغذائي', 'Meal plan')),
            Tab(text: t(context, 'المشتريات والتكلفة', 'Shopping & cost')),
            Tab(text: t(context, 'الأغذية', 'Foods')),
            Tab(text: t(context, 'الوصفات', 'Recipes')),
          ]),
        ),
        body: const TabBarView(children: [_TodayTab(), _PlanTab(), _ShoppingTab(), _FoodsTab(), _RecipeTab()]),
      ),
    );
  }
}

String foodName(BuildContext c, AppState s, String id) {
  final f = s.foods.where((x) => x.id == id);
  if (f.isEmpty) return id;
  return isAr(c) ? f.first.nameAr : f.first.nameEn;
}

/// Add-food flow: search, photo suggestion, barcode — the user always
/// confirms the food and the grams (no weight is inferred from images).
Future<void> addFoodDialog(BuildContext context, {String meal = 'lunch'}) async {
  final s = AppScope.read(context);
  final ne = NutritionEngine(s.foods);
  String? foodId;
  final grams = TextEditingController();
  var m = meal;
  var q = '';
  List<Map<String, dynamic>> suggestions = [];
  String? info;
  final vision = s.modules['food_photo'] == true ? FoodVisionService() : null;

  Future<void> fromPhoto(StateSetter set, {required bool barcode}) async {
    final x = await ImagePicker().pickImage(source: ImageSource.camera, imageQuality: 70, maxWidth: 1280);
    if (x == null || vision == null) return;
    if (barcode) {
      final code = await vision.barcode(x.path);
      final f = code == null ? null : ne.byBarcode(code);
      set(() {
        if (f != null) {
          foodId = f.id;
          grams.text = f.servingG.toStringAsFixed(0);
          info = '${t(context, 'باركود', 'Barcode')} $code';
        } else {
          info = code == null
              ? t(context, 'لم يُقرأ باركود', 'No barcode read')
              : '${t(context, 'المنتج غير موجود في قاعدة البيانات المحلية — أضفه من تبويب الأغذية', 'Product not in local database — add it in the Foods tab')} ($code)';
        }
      });
    } else {
      final labels = await vision.labels(x.path);
      set(() {
        suggestions = ne.suggestFromLabels(labels.map((l) => l['label'] as String).toList());
        info = suggestions.isEmpty
            ? t(context, 'لم يتم التعرف على مكونات مطابقة. اختر يدوياً.', 'No matching foods recognised. Pick manually.')
            : t(context, 'اقتراحات تقديرية — اختر الصنف الصحيح وصحّح الوزن.', 'Estimated suggestions — choose the right item and correct the weight.');
      });
    }
  }

  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => StatefulBuilder(builder: (d, set) {
      final results = s.foods
          .where((f) => q.isEmpty || '${f.nameAr} ${f.nameEn}'.toLowerCase().contains(q.toLowerCase()))
          .take(30)
          .toList();
      return AlertDialog(
        title: Text(t(d, 'إضافة طعام', 'Add food')),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              DropdownButtonFormField<String>(
                value: m,
                items: [for (final k in mealLabels.keys) DropdownMenuItem(value: k, child: Text(opt(d, mealLabels, k)))],
                onChanged: (v) => set(() => m = v!),
              ),
              if (vision != null)
                Row(children: [
                  Expanded(child: TextButton.icon(onPressed: () => fromPhoto(set, barcode: false), icon: const Icon(Icons.photo_camera), label: Text(t(d, 'صورة الوجبة', 'Meal photo')))),
                  Expanded(child: TextButton.icon(onPressed: () => fromPhoto(set, barcode: true), icon: const Icon(Icons.qr_code_scanner), label: Text(t(d, 'باركود', 'Barcode')))),
                ]),
              if (info != null) Text(info!, style: Theme.of(d).textTheme.bodySmall),
              if (suggestions.isNotEmpty)
                Wrap(spacing: 6, children: [
                  for (final sg in suggestions)
                    ChoiceChip(
                      label: Text(foodName(d, s, sg['food_id'] as String)),
                      selected: foodId == sg['food_id'],
                      onSelected: (_) => set(() {
                        foodId = sg['food_id'] as String;
                        grams.text = (sg['suggested_grams'] as num).toStringAsFixed(0);
                      }),
                    ),
                ]),
              TextField(decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: t(d, 'بحث', 'Search')), onChanged: (v) => set(() => q = v)),
              SizedBox(
                height: 200,
                child: ListView(children: [
                  for (final f in results)
                    RadioListTile<String>(
                      dense: true,
                      value: f.id,
                      groupValue: foodId,
                      title: Text(isAr(d) ? f.nameAr : f.nameEn),
                      subtitle: Text('${f.kcal.round()} kcal/100g${f.approx ? ' • ${t(d, 'قيم تقريبية', 'approx.')}' : ''}'),
                      onChanged: (v) => set(() {
                        foodId = v;
                        grams.text = f.servingG.toStringAsFixed(0);
                      }),
                    ),
                ]),
              ),
              NumField(t(d, 'الكمية (غرام)', 'Amount (g)'), grams, suffix: 'g'),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(t(d, 'إلغاء', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(t(d, 'إضافة', 'Add'))),
        ],
      );
    }),
  );
  await vision?.dispose();
  final g = numOf(grams);
  if (ok == true && foodId != null && g != null && g > 0 && g < 3000) {
    await s.db.addRecord(s.uid, 'meal', {'food_id': foodId, 'grams': g, 'meal': m});
  }
}

class _TodayTab extends StatefulWidget {
  const _TodayTab();
  @override
  State<_TodayTab> createState() => _TodayTabState();
}

class _TodayTabState extends State<_TodayTab> {
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final today = DateTime.now();
    final start = DateTime(today.year, today.month, today.day);
    return FutureBuilder(
      future: Future.wait([s.targets(), s.db.records(s.uid, 'meal', since: start), s.db.records(s.uid, 'water', since: start)]),
      builder: (c, snap) {
        if (!snap.hasData) return const Center(child: CircularProgressIndicator());
        final tg = snap.data![0] as Map<String, dynamic>?;
        final meals = snap.data![1] as List<Map<String, dynamic>>;
        final water = (snap.data![2] as List<Map<String, dynamic>>).fold<double>(0, (a, w) => a + (w['ml'] as num).toDouble());
        final ne = NutritionEngine(s.foods);
        final tot = ne.total(meals.map((m) => {'food_id': m['food_id'], 'grams': m['grams']}).toList());
        double pct(num v, num? tgt) => tgt == null || tgt == 0 ? 0 : (v / tgt).clamp(0, 1.5).toDouble();
        return ListView(padding: const EdgeInsets.only(bottom: 90), children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: StatGrid(children: [
              StatTile(label: t(context, 'السعرات', 'Calories'), value: '${tot.kcal.round()} / ${fmt(tg?['kcal'])}'),
              StatTile(label: t(context, 'البروتين', 'Protein'), value: '${tot.protein.round()} / ${fmt(tg?['protein'])} g'),
              StatTile(label: t(context, 'الكربوهيدرات', 'Carbs'), value: '${tot.carb.round()} / ${fmt(tg?['carb'])} g', color: AmeColors.amber),
              StatTile(label: t(context, 'الدهون', 'Fat'), value: '${tot.fat.round()} / ${fmt(tg?['fat'])} g', color: AmeColors.amber),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: LinearProgressIndicator(value: pct(tot.kcal, tg?['kcal'] as num?), minHeight: 8),
          ),
          SectionCard(
            title: t(context, 'المياه', 'Water'),
            icon: Icons.water_drop,
            trailing: Text('${water.round()} / ${fmt(tg?['fluids_ml'])} ml'),
            child: Wrap(spacing: 8, children: [
              for (final ml in [150, 250, 500])
                ActionChip(
                  avatar: const Icon(Icons.add, size: 16),
                  label: Text('$ml ml'),
                  onPressed: () async {
                    await s.db.addRecord(s.uid, 'water', {'ml': ml});
                    setState(() {});
                  },
                ),
            ]),
          ),
          for (final k in mealLabels.keys)
            SectionCard(
              title: opt(context, mealLabels, k),
              icon: Icons.restaurant_menu,
              trailing: IconButton(
                  icon: const Icon(Icons.add_circle, color: AmeColors.green),
                  onPressed: () async {
                    await addFoodDialog(context, meal: k);
                    setState(() {});
                  }),
              child: Column(children: [
                for (final m in meals.where((m) => (m['meal'] ?? 'lunch') == k))
                  ListTile(
                    dense: true,
                    title: Text(foodName(context, s, m['food_id'] as String)),
                    subtitle: Text('${(m['grams'] as num).round()} g • ${ne.total([{'food_id': m['food_id'], 'grams': m['grams']}]).kcal.round()} kcal'),
                    trailing: IconButton(
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () async {
                          await s.db.deleteRecord(m['id'] as int);
                          setState(() {});
                        }),
                  ),
              ]),
            ),
          const Disclaimer(
              ar: 'القيم الغذائية تقديرية من قاعدة بيانات محلية. لا يحدد البرنامج وزن الطعام أو سعراته من الصورة وحدها.',
              en: 'Nutrition values are estimates from a local database. The app never infers food weight or calories from a photo alone.'),
        ]);
      },
    );
  }
}

class _PlanTab extends StatefulWidget {
  const _PlanTab();
  @override
  State<_PlanTab> createState() => _PlanTabState();
}

class _PlanTabState extends State<_PlanTab> {
  Map<String, dynamic>? week;
  bool economical = false;
  bool pricedOnly = false;
  bool localDishes = true;
  bool ramadanMode = false;
  int day = 0;

  @override
  void initState() {
    super.initState();
    final s = AppScope.read(context);
    s.db.activePlan(s.uid, 'nutrition').then((p) {
      if (mounted) setState(() => week = p);
    });
  }

  Future<void> _build() async {
    final s = AppScope.read(context);
    final tg = await s.targets();
    if (tg == null) {
      if (mounted) toast(context, t(context, 'أكمل الملف الشخصي أولاً', 'Complete your profile first'));
      return;
    }
    final allergies = ((s.profile?['allergies'] as List?) ?? const []).cast<String>().toSet();
    final excluded = ((s.profile?['excluded_foods'] as List?) ?? const []).cast<String>().toSet();
    final available = pricedOnly ? s.foods.where((f) => f.pricePerKg != null).map((f) => f.id).toSet() : null;
    final w = NutritionEngine(s.foods).buildWeek(
      target: Nutrients((tg['kcal'] as num).toDouble(), (tg['protein'] as num).toDouble(), (tg['carb'] as num).toDouble(), (tg['fat'] as num).toDouble()),
      allergies: allergies,
      excluded: excluded,
      available: available == null || available.isEmpty ? null : available,
      economical: economical,
      ramadan: ramadanMode,
      localDishes: localDishes,
    );
    w['created'] = DateTime.now().toIso8601String();
    w['economical'] = economical;
    await s.db.savePlan(s.uid, 'nutrition', w);
    await s.db.audit(s.actor, 'nutrition_plan_generated', 'plan');
    setState(() => week = w);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final days = (week?['days'] as List?)?.cast<Map<String, dynamic>>();
    return ListView(padding: const EdgeInsets.all(8), children: [
      SwitchListTile(value: economical, onChanged: (v) => setState(() => economical = v), title: Text(t(context, 'وجبات اقتصادية (حسب الأسعار المسجلة)', 'Economical meals (uses recorded prices)'))),
      SwitchListTile(value: pricedOnly, onChanged: (v) => setState(() => pricedOnly = v), title: Text(t(context, 'الأصناف المتوفرة عندي فقط (التي سجّلت لها سعراً)', 'Only foods I have (with a recorded price)'))),
      SwitchListTile(value: localDishes, onChanged: (v) => setState(() => localDishes = v), title: Text(t(context, 'تضمين الأطباق الشعبية (مقلوبة، مسخن، مجدرة...)', 'Include traditional dishes (maqluba, musakhan, mujaddara...)'))),
      if (s.ramadanActive)
        SwitchListTile(value: ramadanMode, onChanged: (v) => setState(() => ramadanMode = v), title: Text(t(context, 'جدول رمضان (إفطار، بعد التراويح، سحور)', 'Ramadan plan (iftar, after taraweeh, suhoor)'))),
      FilledButton.icon(onPressed: _build, icon: const Icon(Icons.auto_awesome), label: Text(t(context, 'إنشاء جدول أسبوعي', 'Generate weekly plan'))),
      if (days != null) ...[
        const SizedBox(height: 8),
        SegmentedButton<int>(
          segments: [for (var i = 0; i < days.length; i++) ButtonSegment(value: i, label: Text('${i + 1}'))],
          selected: {day},
          onSelectionChanged: (v) => setState(() => day = v.first),
        ),
        _dayView(context, s, days[day]),
      ] else
        emptyState(context, 'لا يوجد جدول غذائي بعد', 'No meal plan yet', icon: Icons.restaurant),
      const Disclaimer(
          ar: 'الجدول الغذائي إرشادي. أصحاب الأمراض المزمنة أو القيود الصحية يجب أن يراجعوا أخصائي تغذية.',
          en: 'The meal plan is guidance only. People with chronic conditions should consult a dietitian.'),
    ]);
  }

  Widget _dayView(BuildContext context, AppState s, Map<String, dynamic> d) {
    final meals = Map<String, dynamic>.from(d['meals'] as Map);
    final tot = Map<String, dynamic>.from(d['total'] as Map);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${tot['kcal']} kcal • P ${tot['protein']} • C ${tot['carb']} • F ${tot['fat']} • ${t(context, 'انحراف', 'deviation')} ${d['kcal_deviation_pct']}%'),
          for (final e in meals.entries) ...[
            const SizedBox(height: 6),
            Text(opt(context, mealLabels, e.key), style: Theme.of(context).textTheme.titleSmall),
            for (final it in (e.value as List))
              Row(children: [
                Expanded(child: Text('• ${foodName(context, s, it['food_id'] as String)} — ${(it['grams'] as num).round()} g')),
                IconButton(
                  tooltip: t(context, 'تسجيل كوجبة', 'Log as eaten'),
                  icon: const Icon(Icons.playlist_add_check, size: 20),
                  onPressed: () async {
                    await s.db.addRecord(s.uid, 'meal', {'food_id': it['food_id'], 'grams': it['grams'], 'meal': e.key, 'from_plan': true});
                    if (context.mounted) toast(context, t(context, 'تم التسجيل', 'Logged'));
                  },
                ),
              ]),
          ],
        ]),
      ),
    );
  }
}

class _ShoppingTab extends StatelessWidget {
  const _ShoppingTab();
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return FutureBuilder<Map<String, dynamic>?>(
      future: s.db.activePlan(s.uid, 'nutrition'),
      builder: (c, snap) {
        final w = snap.data;
        if (w == null) return emptyState(context, 'أنشئ جدولاً غذائياً أولاً', 'Generate a meal plan first');
        final days = (w['days'] as List).cast<Map<String, dynamic>>();
        final ne = NutritionEngine(s.foods);
        final list = ne.shoppingList(days);
        final cost = ne.costOf(days);
        return ListView(children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: StatGrid(children: [
              StatTile(label: t(context, 'يومياً', 'Daily'), value: fmt(cost['daily'] as num?, 2)),
              StatTile(label: t(context, 'أسبوعياً', 'Weekly'), value: fmt(cost['weekly'] as num?, 2)),
              StatTile(label: t(context, 'شهرياً', 'Monthly'), value: fmt(cost['monthly'] as num?, 2)),
              StatTile(label: t(context, 'أصناف بلا سعر', 'Unpriced items'), value: '${cost['unpriced_items']}', color: AmeColors.amber),
            ]),
          ),
          for (final it in list)
            ListTile(
              dense: true,
              leading: const Icon(Icons.shopping_basket_outlined),
              title: Text(foodName(context, s, it['food_id'] as String)),
              subtitle: Text('${((it['grams'] as num) / 1000).toStringAsFixed(2)} kg'),
              trailing: Text(it['cost'] == null ? t(context, 'بلا سعر', 'no price') : (it['cost'] as num).toStringAsFixed(2)),
            ),
          const Disclaimer(ar: 'التكلفة محسوبة من الأسعار التي تسجلها في تبويب الأغذية.', en: 'Cost uses the prices you record in the Foods tab.'),
        ]);
      },
    );
  }
}

class _FoodsTab extends StatefulWidget {
  const _FoodsTab();
  @override
  State<_FoodsTab> createState() => _FoodsTabState();
}

class _FoodsTabState extends State<_FoodsTab> {
  String q = '';

  Future<void> _edit(Food? f) async {
    final s = AppScope.read(context);
    final c = {
      'name_ar': TextEditingController(text: f?.nameAr ?? ''),
      'name_en': TextEditingController(text: f?.nameEn ?? ''),
      'kcal': TextEditingController(text: f?.kcal.toString() ?? ''),
      'protein': TextEditingController(text: f?.protein.toString() ?? ''),
      'carb': TextEditingController(text: f?.carb.toString() ?? ''),
      'fat': TextEditingController(text: f?.fat.toString() ?? ''),
      'serving_g': TextEditingController(text: f?.servingG.toString() ?? '100'),
      'price_per_kg': TextEditingController(text: f?.pricePerKg?.toString() ?? ''),
      'barcode': TextEditingController(text: f?.barcode ?? ''),
    };
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(f == null ? t(d, 'طعام جديد (لكل 100 غ)', 'New food (per 100 g)') : t(d, 'تعديل', 'Edit')),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (final k in ['name_ar', 'name_en', 'barcode']) TextField(controller: c[k], decoration: InputDecoration(labelText: k)),
            for (final k in ['kcal', 'protein', 'carb', 'fat', 'serving_g', 'price_per_kg']) NumField(k, c[k]!),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(t(d, 'إلغاء', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(t(d, 'حفظ', 'Save'))),
        ],
      ),
    );
    if (ok != true) return;
    final vals = {for (final k in ['kcal', 'protein', 'carb', 'fat', 'serving_g']) k: numOf(c[k]!)};
    if (vals.values.any((v) => v == null || v < 0) || c['name_ar']!.text.trim().isEmpty) {
      if (mounted) toast(context, t(context, 'بيانات غير مكتملة', 'Incomplete data'));
      return;
    }
    final kcalFromMacros = vals['protein']! * 4 + vals['carb']! * 4 + vals['fat']! * 9;
    final id = f?.id ?? 'u${s.uid}_${DateTime.now().millisecondsSinceEpoch}';
    final data = {
      ...(f?.toJson() ?? {'group': 'other', 'allergens': [], 'labels': [], 'approx': true}),
      'id': id,
      'name_ar': c['name_ar']!.text.trim(),
      'name_en': c['name_en']!.text.trim().isEmpty ? c['name_ar']!.text.trim() : c['name_en']!.text.trim(),
      ...vals,
      'price_per_kg': numOf(c['price_per_kg']!),
      'barcode': c['barcode']!.text.trim().isEmpty ? null : c['barcode']!.text.trim(),
    };
    // Users may add their own foods and record prices. Changing the nutrient
    // values of a bundled food needs edit_foods; otherwise it waits for approval.
    final bundled = f != null && !f.id.startsWith('u') && !f.id.startsWith('recipe_');
    final changedNutrients = bundled && (vals['kcal'] != f.kcal || vals['protein'] != f.protein || vals['carb'] != f.carb || vals['fat'] != f.fat);
    final status = (!changedNutrients || s.can(Perm.editFoods)) ? 'approved' : 'pending';
    await s.db.putContent('food', id, data, actor: s.actor, status: status, reason: f == null ? 'user_food' : 'edit_food');
    if (status == 'pending' && mounted) {
      toast(context, t(context, 'تعديل القيم الغذائية بانتظار اعتماد المشرف.', 'Nutrient change is waiting for admin approval.'));
    }
    await s.reloadKnowledge();
    if (mounted) {
      if ((kcalFromMacros - vals['kcal']!).abs() > vals['kcal']! * 0.2 + 20) {
        toast(context, t(context, 'تنبيه: السعرات لا تتوافق مع المغذيات الكبرى المدخلة — راجع القيم.', 'Warning: calories do not match the macros entered — check values.'));
      }
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final list = s.foods.where((f) => q.isEmpty || '${f.nameAr} ${f.nameEn}'.toLowerCase().contains(q.toLowerCase())).toList();
    return Scaffold(
      floatingActionButton: FloatingActionButton(onPressed: () => _edit(null), child: const Icon(Icons.add)),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: TextField(decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: t(context, 'بحث', 'Search')), onChanged: (v) => setState(() => q = v)),
        ),
        Expanded(
          child: ListView.builder(
            itemCount: list.length,
            itemBuilder: (c, i) {
              final f = list[i];
              return ListTile(
                dense: true,
                title: Text(isAr(context) ? f.nameAr : f.nameEn),
                subtitle: Text('${f.kcal.round()} kcal • P ${f.protein} • C ${f.carb} • F ${f.fat} /100g'
                    '${f.allergens.isNotEmpty ? ' • ${f.allergens.map((a) => opt(context, allergenLabels, a)).join('، ')}' : ''}'),
                trailing: Text(f.pricePerKg == null ? '' : '${f.pricePerKg}/kg'),
                onTap: () => _edit(f),
              );
            },
          ),
        ),
      ]),
    );
  }
}

class _RecipeTab extends StatefulWidget {
  const _RecipeTab();
  @override
  State<_RecipeTab> createState() => _RecipeTabState();
}

class _RecipeTabState extends State<_RecipeTab> {
  final items = <Map<String, dynamic>>[];
  final servings = TextEditingController(text: '4');
  final name = TextEditingController();

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final ne = NutritionEngine(s.foods);
    final n = int.tryParse(servings.text) ?? 1;
    final per = items.isEmpty || n <= 0 ? null : ne.recipePerServing(items, n);
    return ListView(padding: const EdgeInsets.all(12), children: [
      TextField(controller: name, decoration: InputDecoration(labelText: t(context, 'اسم الوصفة', 'Recipe name'))),
      NumField(t(context, 'عدد الحصص', 'Servings'), servings, decimal: false),
      for (final (i, it) in items.indexed)
        ListTile(
          dense: true,
          title: Text(foodName(context, s, it['food_id'] as String)),
          subtitle: Text('${it['grams']} g'),
          trailing: IconButton(icon: const Icon(Icons.remove_circle_outline), onPressed: () => setState(() => items.removeAt(i))),
        ),
      OutlinedButton.icon(
        icon: const Icon(Icons.add),
        label: Text(t(context, 'إضافة مكوّن', 'Add ingredient')),
        onPressed: () async {
          final f = await showDialog<Food>(
            context: context,
            builder: (d) => SimpleDialog(children: [for (final f in s.foods) SimpleDialogOption(onPressed: () => Navigator.pop(d, f), child: Text(isAr(d) ? f.nameAr : f.nameEn))]),
          );
          if (f == null || !context.mounted) return;
          final g = await promptText(context, t(context, 'الكمية بالغرام', 'Grams'), initial: f.servingG.toStringAsFixed(0));
          final gv = double.tryParse(g ?? '');
          if (gv != null && gv > 0) setState(() => items.add({'food_id': f.id, 'grams': gv}));
        },
      ),
      if (per != null)
        Card(
          child: ListTile(
            title: Text(t(context, 'لكل حصة', 'Per serving')),
            subtitle: Text('${per.kcal} kcal • P ${per.protein} g • C ${per.carb} g • F ${per.fat} g${per.cost > 0 ? ' • ${per.cost}' : ''}'),
          ),
        ),
      if (per != null)
        FilledButton(
          onPressed: () async {
            if (name.text.trim().isEmpty) return;
            final id = 'recipe_${s.uid}_${DateTime.now().millisecondsSinceEpoch}';
            final total = items.fold<double>(0, (a, b) => a + (b['grams'] as double));
            final all = ne.total(items);
            final f100 = all.scale(100 / total).rounded();
            await s.db.putContent('food', id, {
              'id': id, 'name_ar': name.text.trim(), 'name_en': name.text.trim(), 'group': 'recipe',
              'kcal': f100.kcal, 'protein': f100.protein, 'carb': f100.carb, 'fat': f100.fat,
              'serving_g': (total / n).roundToDouble(), 'allergens': <String>{
                for (final it in items) ...s.foods.firstWhere((f) => f.id == it['food_id']).allergens
              }.toList(),
              'labels': [], 'approx': true, 'price_per_kg': all.cost > 0 ? (all.cost / total * 1000) : null, 'ingredients': items,
            }, actor: s.actor, reason: 'user_recipe');
            await s.reloadKnowledge();
            if (context.mounted) toast(context, t(context, 'حُفظت الوصفة كصنف غذائي', 'Recipe saved as a food'));
            setState(() => items.clear());
          },
          child: Text(t(context, 'حفظ الوصفة', 'Save recipe')),
        ),
    ]);
  }
}
