"""Mirror of lib/engines/calc_engine.dart."""
from .num import round0, round1, dround

ACTIVITY = {'sedentary': 1.2, 'light': 1.375, 'moderate': 1.55, 'very': 1.725, 'extreme': 1.9}
DEFICIT_GOALS = {'loseWeight', 'burnFat'}
SURPLUS_GOALS = {'buildMuscle', 'gainMass'}


def energy_mode(goal):
    if goal in DEFICIT_GOALS:
        return 'deficit'
    if goal in SURPLUS_GOALS:
        return 'surplus'
    return 'maintenance'


def bmi(kg, cm):
    if kg <= 0 or cm <= 0:
        raise ValueError('weight and height must be > 0')
    m = cm / 100.0
    v = kg / (m * m)
    if v < 18.5: c = 'underweight'
    elif v < 25: c = 'normal'
    elif v < 30: c = 'overweight'
    elif v < 35: c = 'obese_1'
    elif v < 40: c = 'obese_2'
    else: c = 'obese_3'
    return round1(v), c


def waist_to_height(waist, cm):
    return dround(waist / cm * 1000) / 1000


def bmr_mifflin(sex, kg, cm, age):
    base = 10 * kg + 6.25 * cm - 5 * age
    return round0(base + 5 if sex == 'male' else base - 161)


def bmr_harris(sex, kg, cm, age):
    if sex == 'male':
        v = 88.362 + 13.397 * kg + 4.799 * cm - 5.677 * age
    else:
        v = 447.593 + 9.247 * kg + 3.098 * cm - 4.330 * age
    return round0(v)


def bmr_katch(kg, bf):
    return round0(370 + 21.6 * kg * (1 - bf / 100))


def tdee(bmr, level):
    if level not in ACTIVITY:
        raise ValueError(level)
    return round0(bmr * ACTIVITY[level])


def target_calories(tdee_v, bmr, sex, mode, level='beginner', deficit_pct=0.20):
    if mode == 'maintenance':
        return tdee_v
    if mode == 'surplus':
        p = 0.10 if level == 'beginner' else 0.05
        return round0(tdee_v * (1 + p))
    pct = min(max(deficit_pct, 0.05), 0.25)
    floor = max(bmr, 1500.0 if sex == 'male' else 1200.0)
    return round0(max(tdee_v * (1 - pct), floor))


def protein_per_kg(goal, age):
    mode = energy_mode(goal)
    if mode == 'deficit': v = 2.0
    elif mode == 'surplus': v = 1.8
    else: v = 1.8 if goal in ('strength', 'performance') else 1.4
    if age >= 65 and v < 1.2:
        v = 1.2
    return v


def macros(kcal, kg, cm, goal, age, fat_pct=0.27):
    notes = []
    ref = kg
    if bmi(kg, cm)[0] >= 30:
        m = cm / 100
        ref = 25 * m * m
        notes.append('protein_on_reference_weight')
    protein = round0(protein_per_kg(goal, age) * ref)
    fat = round0(kcal * fat_pct / 9)
    min_fat = round0(0.6 * kg)
    if fat < min_fat:
        fat = min_fat
        notes.append('fat_raised_to_minimum')
    carb = round0((kcal - protein * 4 - fat * 9) / 4)
    if carb < 0:
        carb = 0
        notes.append('carb_floor_zero')
    return {'kcal': kcal, 'protein_g': protein, 'fat_g': fat, 'carb_g': carb, 'notes': notes}


def fluids_ml(kg, hours):
    return round0(35 * kg + 500 * hours)


def activity_kcal(met, kg, minutes):
    return round1(met * 3.5 * kg / 200 * minutes)


def weekly_weight_change_kg(balance):
    return dround(balance * 7 / 7700 * 100) / 100


def epley(load, reps):
    if reps <= 0: raise ValueError
    return load if reps == 1 else round1(load * (1 + reps / 30))


def brzycki(load, reps):
    if reps <= 0 or reps >= 37: raise ValueError
    return load if reps == 1 else round1(load * 36 / (37 - reps))


def estimate_1rm(load, reps, rir=0):
    r = reps + rir
    if r > 12:
        return None
    return round1((epley(load, r) + brzycki(load, r)) / 2)


def rpe_from_rir(rir):
    return float(min(max(10 - rir, 1), 10))


def session_load(rpe, minutes):
    return round1(rpe * minutes)


def linear_slope(xs, ys):
    n = len(xs)
    if n < 2: return None
    mx = sum(xs) / n
    my = sum(ys) / n
    num = sum((x - mx) * (y - my) for x, y in zip(xs, ys))
    den = sum((x - mx) ** 2 for x in xs)
    return None if den == 0 else num / den


def adherence_pct(done, planned):
    return 0.0 if planned <= 0 else round1(min(max(done / planned * 100, 0), 100))


def goal_progress_pct(start, cur, target):
    if start == target: return 100
    return round1(min(max((start - cur) / (start - target) * 100, 0), 100))


def volume_load(sets):
    return round1(sum(r * l for r, l in sets))


def intensity_pct(load, one_rm):
    return 0.0 if one_rm <= 0 else round1(load / one_rm * 100)
