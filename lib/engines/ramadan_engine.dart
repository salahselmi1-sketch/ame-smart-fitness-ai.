// AME Ramadan Engine — pure Dart, mirrored by reference/ame_ref/ramadan.py.
// 1) Prayer times (Fajr = end of suhoor, Maghrib = iftar) from the standard
//    approximate solar-coordinate formulas with one refinement pass.
//    Verified against a published Hebron table (Umm al-Qura): 0–1 min.
//    Users can add per-prayer minute adjustments to match their local calendar.
// 2) A fasting-day plan: training windows, meal split, hydration schedule and
//    safety flags. Conservative by design; never prescribes fasted HIIT.
import 'dart:math' as math;

double _r(double x) => x * math.pi / 180;
double _d(double x) => x * 180 / math.pi;
double _fix(double a, double b) {
  final v = a - b * (a / b).floor();
  return v < 0 ? v + b : v;
}

double _round(double x) => x.roundToDouble();

/// method → (fajr angle, isha angle, isha minutes after maghrib)
const prayerMethods = <String, (double, double?, int?)>{
  'mwl': (18.0, 17.0, null),
  'egypt': (19.5, 17.5, null),
  'umm_al_qura': (18.5, null, 90),
  'isna': (15.0, 15.0, null),
  'jordan': (18.0, 18.0, null),
};

const prayerMethodLabels = {
  'umm_al_qura': ['أم القرى', 'Umm al-Qura'],
  'mwl': ['رابطة العالم الإسلامي', 'Muslim World League'],
  'egypt': ['الهيئة المصرية', 'Egyptian Authority'],
  'jordan': ['وزارة الأوقاف الأردنية', 'Jordan Awqaf'],
  'isna': ['أمريكا الشمالية ISNA', 'ISNA'],
};

/// Common cities (lat, lng). Location stays on the device.
const cityPresets = <String, (String, String, double, double)>{
  'hebron': ('الخليل', 'Hebron', 31.5326, 35.0998),
  'jerusalem': ('القدس', 'Jerusalem', 31.7683, 35.2137),
  'bethlehem': ('بيت لحم', 'Bethlehem', 31.7054, 35.2024),
  'ramallah': ('رام الله', 'Ramallah', 31.9038, 35.2034),
  'nablus': ('نابلس', 'Nablus', 32.2211, 35.2544),
  'jenin': ('جنين', 'Jenin', 32.4608, 35.2952),
  'gaza': ('غزة', 'Gaza', 31.5017, 34.4668),
  'amman': ('عمّان', 'Amman', 31.9454, 35.9284),
  'cairo': ('القاهرة', 'Cairo', 30.0444, 31.2357),
  'damascus': ('دمشق', 'Damascus', 33.5138, 36.2765),
  'beirut': ('بيروت', 'Beirut', 33.8938, 35.5018),
  'riyadh': ('الرياض', 'Riyadh', 24.7136, 46.6753),
  'makkah': ('مكة المكرمة', 'Makkah', 21.3891, 39.8579),
  'dubai': ('دبي', 'Dubai', 25.2048, 55.2708),
  'baghdad': ('بغداد', 'Baghdad', 33.3152, 44.3661),
};

class PrayerTimes {
  static double julian(int y, int m, int d) {
    if (m <= 2) {
      y -= 1;
      m += 12;
    }
    final a = (y / 100).floor();
    final b = 2 - a + (a / 4).floor();
    return (365.25 * (y + 4716)).floor() + (30.6001 * (m + 1)).floor() + d + b - 1524.5;
  }

  /// (declination°, equation of time in hours)
  static (double, double) sun(double jd) {
    final dd = jd - 2451545.0;
    final g = _fix(357.529 + 0.98560028 * dd, 360);
    final q = _fix(280.459 + 0.98564736 * dd, 360);
    final l = _fix(q + 1.915 * math.sin(_r(g)) + 0.020 * math.sin(_r(2 * g)), 360);
    final e = 23.439 - 0.00000036 * dd;
    final ra = _d(math.atan2(math.cos(_r(e)) * math.sin(_r(l)), math.cos(_r(l)))) / 15;
    var eqt = q / 15 - _fix(ra, 24);
    eqt = eqt - 24 * _pyRound(eqt / 24);
    final decl = _d(math.asin(math.sin(_r(e)) * math.sin(_r(l))));
    return (decl, eqt);
  }

  /// Python's round() (banker's) — only used for |x| < 1 here, where it equals
  /// nearest-integer except at exactly ±0.5, which cannot occur for eqt/24.
  static double _pyRound(double x) => x.roundToDouble();

  static double _noon(double jd0, double t, double lng, double tz) {
    final (_, eqt) = sun(jd0 + (t - tz) / 24);
    return 12 + tz - lng / 15 - eqt;
  }

  static double? _hourAngle(double jd0, double t, double lat, double angle) {
    final (decl, _) = sun(jd0 + t / 24);
    final c = (-math.sin(_r(angle)) - math.sin(_r(lat)) * math.sin(_r(decl))) /
        (math.cos(_r(lat)) * math.cos(_r(decl)));
    if (c < -1 || c > 1) return null;
    return _d(math.acos(c)) / 15;
  }

  /// Decimal local hours for fajr, sunrise, dhuhr, maghrib, isha (null when
  /// undefined, e.g. extreme latitudes). [tz] in hours (include DST).
  static Map<String, double?> compute(int y, int m, int d, double lat, double lng, double tz,
      {String method = 'umm_al_qura', Map<String, int> adjust = const {}, bool ramadan = false}) {
    final (fa, ia, imin) = prayerMethods[method] ?? prayerMethods['umm_al_qura']!;
    final jd0 = julian(y, m, d) - lng / (15 * 24);
    final res = <String, double?>{};
    final specs = <(String, double?, int, double)>[
      ('fajr', fa, -1, 5),
      ('sunrise', 0.833, -1, 6),
      ('maghrib', 0.833, 1, 18),
      ('isha', ia, 1, 19),
      ('dhuhr', null, 0, 12),
    ];
    for (final (name, angle, sign, guess) in specs) {
      if (angle == null && name == 'isha') continue;
      double? t = guess;
      for (var i = 0; i < 2; i++) {
        final noon = _noon(jd0, t!, lng, tz);
        if (name == 'dhuhr') {
          t = noon;
          continue;
        }
        final ha = _hourAngle(jd0, t - tz, lat, angle!);
        if (ha == null) {
          t = null;
          break;
        }
        t = noon + sign * ha;
      }
      res[name] = t;
    }
    final out = {for (final e in res.entries) e.key: e.value == null ? null : e.value! + (adjust[e.key] ?? 0) / 60};
    if (imin != null) {
      // Fixed interval after the (adjusted) maghrib.
      final mins = ramadan ? 120 : imin;
      out['isha'] = out['maghrib'] == null ? null : out['maghrib']! + (mins + (adjust['isha'] ?? 0)) / 60;
    }
    return out;
  }

  static String? hhmm(double? h) {
    if (h == null) return null;
    final mins = _round(h * 60).toInt() % (24 * 60);
    return '${(mins ~/ 60).toString().padLeft(2, '0')}:${(mins % 60).toString().padLeft(2, '0')}';
  }

  static DateTime? at(DateTime day, double? h) {
    if (h == null) return null;
    final mins = _round(h * 60).toInt();
    return DateTime(day.year, day.month, day.day).add(Duration(minutes: mins));
  }
}

/// Fasting-related risk factors that warrant a doctor's advice before
/// combining fasting and training (IDF-DAR 2021 risk categories, general
/// medical guidance). Asked in the Ramadan screen; stored locally.
const ramadanRiskLabels = {
  'diabetes_insulin': ['سكري يُعالَج بالإنسولين أو بحبوب تسبب هبوط السكر', 'Diabetes on insulin or hypoglycaemia-causing tablets'],
  'kidney_disease': ['مرض في الكلى', 'Kidney disease'],
  'pregnancy_or_breastfeeding': ['حمل أو رضاعة', 'Pregnancy or breastfeeding'],
  'heart_disease': ['مرض في القلب', 'Heart disease'],
  'eating_disorder_history': ['اضطراب أكل حالي أو سابق', 'Current or past eating disorder'],
  'frequent_medication': ['أدوية يجب أخذها عدة مرات يومياً', 'Medication needed several times a day'],
};

class RamadanEngine {
  static const highRisk = {
    'diabetes_insulin', 'kidney_disease', 'pregnancy_or_breastfeeding', 'heart_disease',
    'eating_disorder_history', 'frequent_medication',
  };

  /// Plan for one day. Times are decimal hours (local).
  static Map<String, dynamic> planDay({
    required double fajr,
    required double maghrib,
    required double? isha,
    required double fluidsMl,
    bool fasting = true,
    String level = 'beginner',
    int age = 30,
    String screening = 'ok',
    Set<String> risk = const {},
    double sleepAt = 23.5,
  }) {
    final flags = (risk.intersection(highRisk).toList()..sort());
    if (age >= 65) flags.add('age_65_plus');
    final consult = flags.isNotEmpty || screening != 'ok';
    final out = <String, dynamic>{'fasting': fasting, 'consult_doctor': consult, 'flags': flags};
    if (!fasting) {
      out.addAll({'windows': <Map<String, dynamic>>[], 'meals': null, 'hydration': null, 'volume_factor': 1.0, 'rpe_cap': null});
      return out;
    }
    final windows = <Map<String, dynamic>>[];
    if (!consult && level != 'beginner') {
      windows.add({
        'id': 'pre_iftar', 'start': maghrib - 75 / 60, 'end': maghrib - 15 / 60, 'rpe_cap': 6, 'max_min': 45,
        'types': ['low_intensity_cardio', 'mobility', 'technique'],
      });
    }
    windows.add({
      'id': 'post_iftar', 'start': maghrib + 2.0, 'end': maghrib + 3.5, 'rpe_cap': consult ? 6 : 8,
      'max_min': consult ? 45 : 60, 'types': ['strength', 'cardio', 'mobility'],
    });
    if (isha != null && isha + 1.5 + 1.0 <= sleepAt) {
      windows.add({
        'id': 'post_taraweeh', 'start': isha + 1.5, 'end': math.min(isha + 2.5, sleepAt - 1.0), 'rpe_cap': 7,
        'max_min': 45, 'types': ['strength', 'mobility'],
      });
    }
    final meals = {
      'iftar': {'time': maghrib, 'share': 0.40, 'start_with': ['water', 'dates']},
      'post_taraweeh_snack': {'time': isha != null ? isha + 1.0 : maghrib + 3, 'share': 0.20},
      'suhoor': {'time': fajr - 45 / 60, 'share': 0.40, 'stop_eating': fajr - 10 / 60},
    };
    final slots = <double>[];
    var t = maghrib + 1.0;
    while (t <= sleepAt - 0.25) {
      slots.add(t);
      t += 1.0;
    }
    final rest = math.max(0.0, fluidsMl - 1000);
    var per = slots.isEmpty ? 0.0 : math.min(1000.0, rest / slots.length);
    per = _round(per / 50) * 50;
    final sched = <Map<String, dynamic>>[
      {'time': maghrib, 'ml': 500.0},
      for (final s in slots)
        if (per > 0) {'time': s, 'ml': per},
      {'time': fajr - 45 / 60, 'ml': 500.0},
    ];
    final total = sched.fold<double>(0, (a, x) => a + (x['ml'] as double));
    out.addAll({
      'windows': windows,
      'recommended': 'post_iftar',
      'meals': meals,
      'hydration': {
        'schedule': sched,
        'total_ml': total,
        'target_ml': fluidsMl,
        'covered_pct': fluidsMl == 0 ? null : _round(total / fluidsMl * 100),
      },
      'volume_factor': 0.8,
      'rpe_cap': 8,
      'hiit_allowed': false,
      'fasting_hours': _round((maghrib - fajr) * 10) / 10,
    });
    return out;
  }

  /// Day number within Ramadan (1-based) or null outside it.
  static int? dayOf(DateTime start, int length, DateTime today) {
    final d = DateTime(today.year, today.month, today.day).difference(DateTime(start.year, start.month, start.day)).inDays;
    return (d >= 0 && d < length) ? d + 1 : null;
  }
}
