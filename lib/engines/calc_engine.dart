// AME Fitness Engine — calculations.
// Every formula is documented in docs/FORMULAS.md with its source.
// All outputs are ESTIMATES, not clinical measurements.
import 'dart:math' as math;

enum Sex { male, female }

enum Goal {
  loseWeight,
  burnFat,
  buildMuscle,
  strength,
  gainMass,
  toning,
  fitness,
  muscularEndurance,
  cardioEndurance,
  flexibility,
  balance,
  posture,
  maintain,
  performance,
  rehab,
  seniorFunction,
  injuryPrevention,
}

Goal goalFromName(String s) =>
    Goal.values.firstWhere((g) => g.name == s, orElse: () => Goal.fitness);

/// Energy direction implied by a goal.
enum EnergyMode { deficit, surplus, maintenance }

EnergyMode energyModeFor(Goal g) {
  switch (g) {
    case Goal.loseWeight:
    case Goal.burnFat:
      return EnergyMode.deficit;
    case Goal.buildMuscle:
    case Goal.gainMass:
      return EnergyMode.surplus;
    default:
      return EnergyMode.maintenance;
  }
}

/// Activity factors (FAO/WHO/UNU 2004 PAL ranges; common TDEE multipliers).
const Map<String, double> activityFactors = {
  'sedentary': 1.2,
  'light': 1.375,
  'moderate': 1.55,
  'very': 1.725,
  'extreme': 1.9,
};

class BmiResult {
  final double bmi;
  final String category; // WHO adult categories
  const BmiResult(this.bmi, this.category);
}

class MacroPlan {
  final double kcal;
  final double proteinG;
  final double fatG;
  final double carbG;
  final List<String> notes;
  const MacroPlan(this.kcal, this.proteinG, this.fatG, this.carbG, this.notes);
  Map<String, dynamic> toJson() => {
        'kcal': kcal,
        'protein_g': proteinG,
        'fat_g': fatG,
        'carb_g': carbG,
        'notes': notes,
      };
}

double round1(double v) => (v * 10).roundToDouble() / 10;
double round0(double v) => v.roundToDouble();

class CalcEngine {
  // ---------- Anthropometrics ----------
  static BmiResult bmi(double weightKg, double heightCm) {
    if (weightKg <= 0 || heightCm <= 0) {
      throw ArgumentError('weight and height must be > 0');
    }
    final m = heightCm / 100.0;
    final v = weightKg / (m * m);
    String c;
    if (v < 18.5) {
      c = 'underweight';
    } else if (v < 25) {
      c = 'normal';
    } else if (v < 30) {
      c = 'overweight';
    } else if (v < 35) {
      c = 'obese_1';
    } else if (v < 40) {
      c = 'obese_2';
    } else {
      c = 'obese_3';
    }
    return BmiResult(round1(v), c);
  }

  /// Waist-to-height ratio (Ashwell). >= 0.5 indicates increased risk.
  static double waistToHeight(double waistCm, double heightCm) =>
      (waistCm / heightCm * 1000).roundToDouble() / 1000;

  // ---------- Energy ----------
  /// Mifflin-St Jeor (1990).
  static double bmrMifflin(Sex sex, double kg, double cm, int age) {
    final base = 10 * kg + 6.25 * cm - 5 * age;
    return round0(sex == Sex.male ? base + 5 : base - 161);
  }

  /// Harris-Benedict revised by Roza & Shizgal (1984).
  static double bmrHarrisBenedict(Sex sex, double kg, double cm, int age) {
    final v = sex == Sex.male
        ? 88.362 + 13.397 * kg + 4.799 * cm - 5.677 * age
        : 447.593 + 9.247 * kg + 3.098 * cm - 4.330 * age;
    return round0(v);
  }

  /// Katch-McArdle — only when a RELIABLE body-fat measurement exists.
  static double bmrKatch(double kg, double bodyFatPct) {
    final lbm = kg * (1 - bodyFatPct / 100);
    return round0(370 + 21.6 * lbm);
  }

  static double tdee(double bmr, String activityLevel) {
    final f = activityFactors[activityLevel];
    if (f == null) throw ArgumentError('unknown activity level $activityLevel');
    return round0(bmr * f);
  }

  /// Daily calorie target. Deficit: 20% of TDEE (max 25%), never below
  /// a floor of max(BMR, 1200 F / 1500 M). Surplus: 10% beginner, 5% otherwise.
  static double targetCalories({
    required double tdee,
    required double bmr,
    required Sex sex,
    required EnergyMode mode,
    String level = 'beginner',
    double deficitPct = 0.20,
  }) {
    switch (mode) {
      case EnergyMode.maintenance:
        return tdee;
      case EnergyMode.surplus:
        final p = level == 'beginner' ? 0.10 : 0.05;
        return round0(tdee * (1 + p));
      case EnergyMode.deficit:
        final pct = deficitPct.clamp(0.05, 0.25).toDouble();
        final floor = math.max(bmr, sex == Sex.male ? 1500.0 : 1200.0);
        return round0(math.max(tdee * (1 - pct), floor));
    }
  }

  /// Protein g/kg per ISSN position stand (Jäger et al., 2017).
  static double proteinPerKg(Goal g, int age) {
    double v;
    switch (energyModeFor(g)) {
      case EnergyMode.deficit:
        v = 2.0;
        break;
      case EnergyMode.surplus:
        v = 1.8;
        break;
      case EnergyMode.maintenance:
        v = (g == Goal.strength || g == Goal.performance) ? 1.8 : 1.4;
        break;
    }
    if (age >= 65 && v < 1.2) v = 1.2; // PROT-AGE (Bauer et al., 2013)
    return v;
  }

  /// Macro split. For BMI >= 30 protein is computed on a reference weight
  /// (weight at BMI 25) to avoid overestimation.
  static MacroPlan macros({
    required double kcal,
    required double weightKg,
    required double heightCm,
    required Goal goal,
    required int age,
    double fatPct = 0.27,
  }) {
    final notes = <String>[];
    double refKg = weightKg;
    final b = bmi(weightKg, heightCm).bmi;
    if (b >= 30) {
      final m = heightCm / 100;
      refKg = 25 * m * m;
      notes.add('protein_on_reference_weight');
    }
    final protein = round0(proteinPerKg(goal, age) * refKg);
    double fat = round0(kcal * fatPct / 9);
    final minFat = round0(0.6 * weightKg);
    if (fat < minFat) {
      fat = minFat;
      notes.add('fat_raised_to_minimum');
    }
    double carb = round0((kcal - protein * 4 - fat * 9) / 4);
    if (carb < 0) {
      carb = 0;
      notes.add('carb_floor_zero');
    }
    return MacroPlan(kcal, protein, fat, carb, notes);
  }

  /// Fluids estimate: 35 ml/kg baseline + 500 ml per hour of exercise.
  static double fluidsMl(double kg, double exerciseHours) =>
      round0(35 * kg + 500 * exerciseHours);

  /// Activity energy (Compendium of Physical Activities):
  /// kcal = MET × 3.5 × kg / 200 × minutes.
  static double activityKcal(double met, double kg, double minutes) =>
      round1(met * 3.5 * kg / 200 * minutes);

  /// Expected weekly weight change (kg) from a daily energy balance,
  /// using the 7700 kcal/kg approximation (static model; real change slows).
  static double weeklyWeightChangeKg(double dailyBalanceKcal) =>
      (dailyBalanceKcal * 7 / 7700 * 100).roundToDouble() / 100;

  // ---------- Training load ----------
  static double epley1RM(double load, int reps) {
    if (reps <= 0) throw ArgumentError('reps must be > 0');
    if (reps == 1) return load;
    return round1(load * (1 + reps / 30));
  }

  static double brzycki1RM(double load, int reps) {
    if (reps <= 0 || reps >= 37) throw ArgumentError('reps must be 1..36');
    if (reps == 1) return load;
    return round1(load * 36 / (37 - reps));
  }

  /// e1RM from a submaximal set, incorporating RIR (reps-to-failure = reps+RIR).
  /// Returns null if reps+RIR > 12 (estimates become unreliable).
  static double? estimate1RM(double load, int reps, {int rir = 0}) {
    final r = reps + rir;
    if (r > 12) return null;
    return round1((epley1RM(load, r) + brzycki1RM(load, r)) / 2);
  }

  /// RIR-based RPE scale (Zourdos et al., 2016): RPE = 10 − RIR.
  static double rpeFromRir(int rir) => (10 - rir).clamp(1, 10).toDouble();
  static int rirFromRpe(double rpe) => (10 - rpe).round().clamp(0, 10).toInt();

  /// Volume load = Σ sets × reps × load.
  static double volumeLoad(List<SetEntry> sets) =>
      round1(sets.fold(0.0, (a, s) => a + s.reps * s.load));

  /// Relative intensity (% of 1RM).
  static double intensityPct(double load, double oneRm) =>
      oneRm <= 0 ? 0.0 : round1(load / oneRm * 100);

  /// Session RPE load (Foster 2001) = session RPE × minutes.
  static double sessionLoad(double rpe, double minutes) => round1(rpe * minutes);

  /// Linear-regression slope of e1RM per week, as % of first value.
  static double? strengthTrendPctPerWeek(List<DatedValue> e1rm) {
    if (e1rm.length < 2) return null;
    final t0 = e1rm.first.date;
    final xs = e1rm.map((e) => e.date.difference(t0).inHours / (24 * 7)).toList();
    final ys = e1rm.map((e) => e.value).toList();
    final slope = linearSlope(xs, ys);
    if (slope == null || ys.first == 0) return null;
    return round1(slope / ys.first * 100);
  }

  static double? linearSlope(List<double> xs, List<double> ys) {
    final n = xs.length;
    if (n < 2) return null;
    final mx = xs.reduce((a, b) => a + b) / n;
    final my = ys.reduce((a, b) => a + b) / n;
    double num = 0, den = 0;
    for (var i = 0; i < n; i++) {
      num += (xs[i] - mx) * (ys[i] - my);
      den += (xs[i] - mx) * (xs[i] - mx);
    }
    if (den == 0) return null;
    return num / den;
  }

  static double adherencePct(int completed, int planned) =>
      planned <= 0 ? 0.0 : round1((completed / planned * 100).clamp(0, 100).toDouble());

  /// Progress toward a target value (works for decreasing or increasing goals).
  static double goalProgressPct(double start, double current, double target) {
    if (start == target) return 100;
    final p = (start - current) / (start - target) * 100;
    return round1(p.clamp(0, 100).toDouble());
  }
}

class SetEntry {
  final int reps;
  final double load;
  const SetEntry(this.reps, this.load);
}

class DatedValue {
  final DateTime date;
  final double value;
  const DatedValue(this.date, this.value);
}
