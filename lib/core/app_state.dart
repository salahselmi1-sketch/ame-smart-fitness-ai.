import 'dart:math' as math;
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'db.dart';
import '../engines/admin_engine.dart';
import '../engines/calc_engine.dart';
import '../engines/inference_engine.dart';
import '../engines/nutrition_engine.dart';
import '../engines/plan_engine.dart';
import '../engines/progress_engine.dart';
import '../engines/ramadan_engine.dart';
import '../engines/safety_engine.dart';

/// Owner-switchable modules.
const defaultModules = {
  'camera_coach': true,
  'nutrition': true,
  'food_photo': true,
  'rehab': true,
  'posture': true,
  'voice': true,
  'sensors': true,
  'health_connect': true,
  'directory': true,
  'reports': true,
  'ai_assistant': false,
  'server_sync': false,
  'ramadan': true,
};

class AppState extends ChangeNotifier {
  final AppDb db;
  AppState(this.db);

  Locale locale = const Locale('ar');
  ThemeMode themeMode = ThemeMode.dark;
  double textScale = 1.0;

  // Knowledge base (assets + approved owner overrides)
  List<Map<String, dynamic>> exercises = [];
  List<Map<String, dynamic>> muscles = [];
  List<Food> foods = [];
  List<Map<String, dynamic>> rules = [];
  Map<String, dynamic> poseRules = {};
  List<Map<String, dynamic>> protocols = [];
  Map<String, dynamic> testsData = {};
  Map<String, bool> modules = Map.of(defaultModules);
  AiPolicy aiPolicy = AiPolicy(enabled: {'explain_recommendation', 'answer_exercise_question'});

  // Session
  Map<String, Object?>? user;
  Map<String, dynamic>? profile;
  bool get loggedIn => user != null;
  int get uid => user!['id'] as int;
  Role get role => roleFromName(user?['role'] as String? ?? 'user');
  String get actor => '${user?['id']}:${user?['name']}';
  bool can(String perm) => loggedIn && Rbac.can(role, perm);

  Future<Map<String, dynamic>> _json(String path) async =>
      jsonDecode(await rootBundle.loadString(path)) as Map<String, dynamic>;

  Future<void> init() async {
    final loc = await db.setting('locale');
    if (loc != null) locale = Locale(loc);
    final th = await db.setting('theme');
    if (th != null) themeMode = th == 'light' ? ThemeMode.light : ThemeMode.dark;
    final ts = await db.setting('text_scale');
    if (ts != null) textScale = double.tryParse(ts) ?? 1.0;
    final mods = await db.setting('modules');
    if (mods != null) {
      modules = {...defaultModules, ...Map<String, bool>.from(jsonDecode(mods) as Map)};
    }
    final ai = await db.setting('ai_policy');
    if (ai != null) aiPolicy = AiPolicy.fromJson(jsonDecode(ai) as Map<String, dynamic>);
    await reloadKnowledge();
    notifyListeners();
  }

  /// Merge bundled content with approved overrides by id. Deleted items are
  /// overrides with {"deleted": true}.
  Future<List<Map<String, dynamic>>> _merge(String entity, List<Map<String, dynamic>> base) async {
    final over = await db.allLatestContent(entity);
    final byId = {for (final b in base) b['id'] as String: b};
    for (final o in over) {
      if (o['status'] != 'approved') continue;
      final d = Map<String, dynamic>.from(o['data'] as Map);
      if (d['deleted'] == true) {
        byId.remove(o['entity_id']);
      } else {
        byId[o['entity_id'] as String] = d;
      }
    }
    final l = byId.values.toList();
    l.sort((a, b) => (a['id'] as String).compareTo(b['id'] as String));
    return l;
  }

  Future<void> reloadKnowledge() async {
    final ex = await _json('assets/data/exercises.json');
    exercises = await _merge('exercise', (ex['exercises'] as List).cast<Map<String, dynamic>>());
    final mu = await _json('assets/data/muscles.json');
    muscles = (mu['muscles'] as List).cast<Map<String, dynamic>>();
    final fo = await _json('assets/data/foods.json');
    final foodMaps = await _merge('food', (fo['foods'] as List).cast<Map<String, dynamic>>());
    foods = foodMaps.map(Food.fromJson).toList();
    final ru = await _json('assets/data/rules.json');
    rules = await _merge('rule', (ru['rules'] as List).cast<Map<String, dynamic>>());
    poseRules = await _json('assets/data/pose_rules.json');
    final poseOver = await db.latestContent('pose_rules', 'all');
    if (poseOver != null && poseOver['status'] == 'approved') {
      poseRules = Map<String, dynamic>.from(poseOver['data'] as Map);
    }
    final pr = await _json('assets/data/protocols.json');
    protocols = await _merge('protocol', (pr['protocols'] as List).cast<Map<String, dynamic>>());
    testsData = await _json('assets/data/tests.json');
  }

  Map<String, dynamic>? exercise(String id) {
    for (final e in exercises) {
      if (e['id'] == id) return e;
    }
    return null;
  }

  String exName(BuildContext c, String id) {
    final e = exercise(id);
    if (e == null) return id;
    return (locale.languageCode == 'ar' ? e['name_ar'] : e['name_en']) as String;
  }

  Future<void> setLocale(String code) async {
    locale = Locale(code);
    await db.setSetting('locale', code);
    notifyListeners();
  }

  Future<void> setTheme(ThemeMode m) async {
    themeMode = m;
    await db.setSetting('theme', m == ThemeMode.light ? 'light' : 'dark');
    notifyListeners();
  }

  Future<void> setTextScale(double v) async {
    textScale = v;
    await db.setSetting('text_scale', v.toString());
    notifyListeners();
  }

  Future<void> setModule(String key, bool on) async {
    modules[key] = on;
    await db.setSetting('modules', jsonEncode(modules));
    await db.audit(actor, 'module_toggle', key, after: on.toString());
    notifyListeners();
  }

  Future<void> setAiPolicy(AiPolicy p) async {
    final before = jsonEncode(aiPolicy.toJson());
    aiPolicy = p;
    await db.setSetting('ai_policy', jsonEncode(p.toJson()));
    await db.audit(actor, 'ai_policy_update', 'ai_policy', before: before, after: jsonEncode(p.toJson()));
    notifyListeners();
  }

  // ---------------- session
  Future<bool> hasOwner() async =>
      (await db.users()).any((u) => u['role'] == Role.superAdmin.name);

  Future<String?> login(int userId, String secret) async {
    final u = (await db.users()).where((x) => x['id'] == userId).toList();
    if (u.isEmpty) return 'not_found';
    if (u.first['active'] != 1) return 'inactive';
    final h = u.first['secret_hash'] as String?;
    if (h != null && h.isNotEmpty && !Pbkdf2.verify(secret, h)) {
      await db.audit('$userId', 'login_failed', 'user');
      return 'bad_secret';
    }
    user = u.first;
    profile = await db.profile(userId);
    await refreshPainExclusions();
    await loadRamadan();
    await db.audit(actor, 'login', 'user');
    notifyListeners();
    return null;
  }

  void refresh() => notifyListeners();

  void logout() {
    user = null;
    profile = null;
    notifyListeners();
  }

  Future<void> saveProfile(Map<String, dynamic> p) async {
    profile = p;
    await db.saveProfile(uid, p);
    notifyListeners();
  }

  // ---------------- derived values
  Sex get sex => profile?['sex'] == 'female' ? Sex.female : Sex.male;
  double? get weight => (profile?['weight_kg'] as num?)?.toDouble();
  double? get height => (profile?['height_cm'] as num?)?.toDouble();
  int get age => (profile?['age'] as num?)?.toInt() ?? 30;
  Goal get goal => goalFromName(profile?['goal'] as String? ?? 'fitness');
  String get level => profile?['fitness_level'] as String? ?? 'beginner';

  Future<double?> latestWeight() async {
    final w = await db.records(uid, 'weight', limit: 1);
    if (w.isNotEmpty) return (w.first['kg'] as num).toDouble();
    return weight;
  }

  /// Energy & macro targets (estimates). Null when profile incomplete.
  Future<Map<String, dynamic>?> targets() async {
    final kg = await latestWeight();
    final cm = height;
    if (kg == null || cm == null || profile?['age'] == null) return null;
    final bf = profile?['body_fat_reliable'] == true ? (profile?['body_fat_pct'] as num?)?.toDouble() : null;
    final bmr = bf != null ? CalcEngine.bmrKatch(kg, bf) : CalcEngine.bmrMifflin(sex, kg, cm, age);
    final tdee = CalcEngine.tdee(bmr, profile?['activity_level'] as String? ?? 'light');
    final kcal = CalcEngine.targetCalories(
        tdee: tdee, bmr: bmr, sex: sex, mode: energyModeFor(goal), level: level);
    final mac = CalcEngine.macros(kcal: kcal, weightKg: kg, heightCm: cm, goal: goal, age: age);
    final minutes = (profile?['minutes_per_session'] as num?)?.toDouble() ?? 0;
    return {
      'bmi': CalcEngine.bmi(kg, cm).bmi,
      'bmi_cat': CalcEngine.bmi(kg, cm).category,
      'bmr': bmr,
      'bmr_formula': bf != null ? 'Katch-McArdle' : 'Mifflin-St Jeor',
      'tdee': tdee,
      'kcal': kcal,
      'protein': mac.proteinG,
      'fat': mac.fatG,
      'carb': mac.carbG,
      'fluids_ml': CalcEngine.fluidsMl(kg, minutes / 60),
      'whtr': profile?['waist_cm'] == null
          ? null
          : CalcEngine.waistToHeight((profile!['waist_cm'] as num).toDouble(), cm),
      'notes': mac.notes,
    };
  }

  Set<String> get restrictions =>
      ((profile?['restrictions'] as List?) ?? const []).cast<String>().toSet();

  SafetyLevel get screeningLevel =>
      SafetyLevel.values.firstWhere((l) => l.name == profile?['screening_level'],
          orElse: () => SafetyLevel.ok);

  PlanInput planInput({Map<String, double> e1rm = const {}}) {
    final eq = ((profile?['equipment'] as List?) ?? const ['none']).cast<String>().toSet()..add('none');
    final conditions = ((profile?['conditions'] as List?) ?? const []).cast<String>().toSet();
    return PlanInput(
      goal: goal,
      level: level,
      daysPerWeek: (profile?['days_per_week'] as num?)?.toInt() ?? 3,
      minutesPerSession: (profile?['minutes_per_session'] as num?)?.toInt() ?? 40,
      equipment: eq,
      restrictions: {...restrictions, ...conditions, ...painExcluded},
      hiitAllowed: SafetyEngine.hiitAllowed(
          screening: screeningLevel, level: level, age: age, conditions: {...conditions, ...restrictions}),
      age: age,
      e1rm: e1rm,
    );
  }

  /// Exercises temporarily excluded due to logged pain (tag "ex:<id>").
  Set<String> painExcluded = {};

  Future<Map<String, double>> e1rmMap() async {
    final sets = await db.records(uid, 'workout_set', since: DateTime.now().subtract(const Duration(days: 60)));
    final m = <String, double>{};
    for (final s in sets) {
      final load = (s['load'] as num?)?.toDouble() ?? 0;
      if (load <= 0) continue;
      final e = CalcEngine.estimate1RM(load, (s['reps'] as num).toInt(), rir: (s['rir'] as num?)?.toInt() ?? 0);
      if (e == null) continue;
      final id = s['exercise_id'] as String;
      if ((m[id] ?? 0) < e) m[id] = e;
    }
    return m;
  }

  Future<Map<String, dynamic>> generatePlan() async {
    final engine = PlanEngine(exercises);
    final plan = engine.generate(planInput(e1rm: await e1rmMap()));
    await db.savePlan(uid, 'training', plan);
    await db.audit(actor, 'plan_generated', 'plan', after: jsonEncode({'split': plan['split']}));
    notifyListeners();
    return plan;
  }

  /// Build inference metrics from stored records.
  Future<Map<String, dynamic>> metrics() async {
    final now = DateTime.now();
    final since = now.subtract(const Duration(days: 45));
    final w = (await db.records(uid, 'weight', since: since))
        .map((r) => WeightEntry(r['ts'] as DateTime, (r['kg'] as num).toDouble()))
        .toList();
    final setsRaw = await db.records(uid, 'workout_set', since: since);
    final sets = setsRaw.map((r) {
      final ex = exercise(r['exercise_id'] as String);
      return WorkoutSet(r['ts'] as DateTime, r['exercise_id'] as String, (ex?['pattern'] ?? '') as String,
          (r['reps'] as num).toInt(), (r['load'] as num?)?.toDouble() ?? 0, (r['rir'] as num?)?.toInt(),
          (r['reps_max'] as num?)?.toInt() ?? 12);
    }).toList();
    final sessions = await db.records(uid, 'session', since: now.subtract(const Duration(days: 14)));
    final plan = await db.activePlan(uid, 'training');
    final planned = plan == null ? 0 : (plan['days_per_week'] as int) * 2;
    final daily = (await db.records(uid, 'daily', since: since))
        .map((r) => DailyLog(r['ts'] as DateTime,
            sleepH: (r['sleep_h'] as num?)?.toDouble(),
            fatigue: (r['fatigue'] as num?)?.toDouble(),
            soreness: (r['soreness'] as num?)?.toDouble(),
            stress: (r['stress'] as num?)?.toDouble(),
            restingHr: (r['rhr'] as num?)?.toDouble()))
        .toList();
    final pain = (await db.records(uid, 'pain', since: since))
        .map((r) => PainLog(r['ts'] as DateTime, (r['intensity'] as num).toInt(), r['exercise_id'] as String?))
        .toList();
    final faults = (await db.records(uid, 'fault', since: since))
        .map((r) => FaultLog(r['ts'] as DateTime, r['exercise_id'] as String, r['code'] as String))
        .toList();
    final meals = await db.records(uid, 'meal', since: now.subtract(const Duration(days: 14)));
    final byDay = <String, List<Map<String, dynamic>>>{};
    for (final m in meals) {
      final d = (m['ts'] as DateTime).toIso8601String().substring(0, 10);
      byDay.putIfAbsent(d, () => []).add(m);
    }
    final ne = NutritionEngine(foods);
    final nut = byDay.entries.map((e) {
      final tot = ne.total(e.value.map((m) => {'food_id': m['food_id'], 'grams': m['grams']}).toList());
      return NutritionDay(DateTime.parse(e.key), tot.kcal, tot.protein);
    }).toList();
    final tg = await targets();
    final steps = await db.records(uid, 'steps', since: now.subtract(const Duration(days: 7)));
    final rhrVals = daily.map((d) => d.restingHr).whereType<double>().toList();
    final out = ProgressEngine.buildMetrics(
      now: now,
      goal: goal.name,
      weights: w,
      sets: sets,
      sessionsPlanned14d: planned,
      sessionsCompleted14d: sessions.length,
      daily: daily,
      pain: pain,
      faults: faults,
      nutrition: nut,
      kcalTarget: (tg?['kcal'] as num?)?.toDouble(),
      proteinTarget: (tg?['protein'] as num?)?.toDouble(),
      missingEquipment: plan?['missing_equipment_count'] as int?,
      avgSteps7d: steps.isEmpty
          ? null
          : steps.map((s) => (s['count'] as num).toDouble()).reduce((a, b) => a + b) / steps.length,
      rhrBaseline: rhrVals.length >= 5 ? rhrVals.reduce((a, b) => a + b) / rhrVals.length : null,
    );
    // Ramadan metrics (only while a configured Ramadan is in progress).
    if (ramadanActive) {
      out['ramadan_active'] = true;
      final water = await db.records(uid, 'water', since: DateTime(now.year, now.month, now.day).subtract(const Duration(days: 3)));
      final fluids = (tg?['fluids_ml'] as num?)?.toDouble();
      final perDay = <String, double>{};
      for (final w in water) {
        final d = (w['ts'] as DateTime).toIso8601String().substring(0, 10);
        if (d == now.toIso8601String().substring(0, 10)) continue; // today is incomplete
        perDay[d] = (perDay[d] ?? 0) + (w['ml'] as num).toDouble();
      }
      if (perDay.isNotEmpty && fluids != null && fluids > 0) {
        final avg = perDay.values.reduce((a, b) => a + b) / perDay.length;
        out['ramadan_water_pct_3d'] = (avg / fluids * 100).roundToDouble();
      }
      final fasted = (await db.records(uid, 'session', since: now.subtract(const Duration(days: 7))))
          .where((x) => x['fasted'] == true && x['rpe'] != null)
          .map((x) => (x['rpe'] as num).toDouble())
          .toList();
      if (fasted.isNotEmpty) out['ramadan_fasted_rpe_max_7d'] = fasted.reduce(math.max);
    }
    return out;
  }

  // ---------------------------------------------------------------- Ramadan
  /// Per-user Ramadan settings: active, start (yyyy-mm-dd), length, lat, lng,
  /// city, method, adjust{prayer: minutes}, risk[], sleep_at, local_dishes.
  Map<String, dynamic> ramadan = {};

  Future<void> loadRamadan() async {
    final r = loggedIn ? await db.setting('ramadan_u$uid') : null;
    ramadan = r == null ? {} : Map<String, dynamic>.from(jsonDecode(r) as Map);
  }

  Future<void> saveRamadan(Map<String, dynamic> r) async {
    ramadan = r;
    await db.setSetting('ramadan_u$uid', jsonEncode(r));
    await db.audit(actor, 'ramadan_settings', 'settings');
    notifyListeners();
  }

  int? ramadanDay([DateTime? d]) {
    if (ramadan['active'] != true || ramadan['start'] == null) return null;
    final start = DateTime.tryParse(ramadan['start'] as String);
    if (start == null) return null;
    return RamadanEngine.dayOf(start, (ramadan['length'] as num?)?.toInt() ?? 30, d ?? DateTime.now());
  }

  bool get ramadanActive => ramadanDay() != null;

  /// Prayer times for [d] at the saved location (null without a location).
  Map<String, double?>? prayerTimesFor(DateTime d) {
    final lat = (ramadan['lat'] as num?)?.toDouble(), lng = (ramadan['lng'] as num?)?.toDouble();
    if (lat == null || lng == null) return null;
    final tz = DateTime(d.year, d.month, d.day, 12).timeZoneOffset.inMinutes / 60;
    return PrayerTimes.compute(d.year, d.month, d.day, lat, lng, tz,
        method: ramadan['method'] as String? ?? 'umm_al_qura',
        adjust: Map<String, int>.from((ramadan['adjust'] as Map?) ?? const {}),
        ramadan: ramadanDay(d) != null);
  }

  /// True between fajr and maghrib on a Ramadan day the user marked as fasting.
  bool isFastingNow([DateTime? now]) {
    final n = now ?? DateTime.now();
    if (ramadanDay(n) == null) return false;
    if (((ramadan['not_fasting'] as List?) ?? const []).contains(n.toIso8601String().substring(0, 10))) return false;
    final pt = prayerTimesFor(n);
    if (pt == null || pt['fajr'] == null || pt['maghrib'] == null) return false;
    final h = n.hour + n.minute / 60;
    return h >= pt['fajr']! && h < pt['maghrib']!;
  }

  /// Full fasting-day plan for [d] (null without a location / fluids target).
  Future<Map<String, dynamic>?> ramadanPlanFor(DateTime d, {bool fasting = true}) async {
    final pt = prayerTimesFor(d);
    final tg = await targets();
    if (pt == null || pt['fajr'] == null || pt['maghrib'] == null || tg == null) return null;
    return RamadanEngine.planDay(
      fajr: pt['fajr']!,
      maghrib: pt['maghrib']!,
      isha: pt['isha'],
      fluidsMl: (tg['fluids_ml'] as num).toDouble(),
      fasting: fasting,
      level: profile?['fitness_level'] as String? ?? 'beginner',
      age: age,
      screening: screeningLevel.name,
      risk: ((ramadan['risk'] as List?) ?? const []).cast<String>().toSet(),
      sleepAt: (ramadan['sleep_at'] as num?)?.toDouble() ?? 23.5,
    )..['prayer_times'] = pt;
  }

  Future<List<Recommendation>> recommendations() async {
    final m = await metrics();
    return InferenceEngine(rules).run(m);
  }

  Future<void> refreshPainExclusions() async {
    final pain = await db.records(uid, 'pain', since: DateTime.now().subtract(const Duration(days: 7)));
    painExcluded = {
      for (final p in pain)
        if ((p['intensity'] as num) >= 7 && p['exercise_id'] != null) 'ex:${p['exercise_id']}'
    };
  }
}

/// Inherited access to [AppState].
class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child}) : super(notifier: state);
  static AppState of(BuildContext c) => c.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;
  static AppState read(BuildContext c) => c.getInheritedWidgetOfExactType<AppScope>()!.notifier!;
}
