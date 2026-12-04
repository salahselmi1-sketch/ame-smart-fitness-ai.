"""Mirror of lib/engines/ramadan_engine.dart.
Prayer times from the standard low-precision solar position formulas
(U.S. Naval Observatory 'approximate solar coordinates'), with one refinement
pass at the estimated event time. Accuracy goal: ±2 min vs official tables;
per-prayer minute adjustments let the user match their local calendar."""
import math
from .num import dround

METHODS = {  # fajr angle, isha angle or minutes after maghrib
    'mwl': (18.0, 17.0, None), 'egypt': (19.5, 17.5, None), 'umm_al_qura': (18.5, None, 90),
    'isna': (15.0, 15.0, None), 'jordan': (18.0, 18.0, None),
}


def _d2r(x): return x * math.pi / 180
def _r2d(x): return x * 180 / math.pi
def _fix(a, b): a = a - b * math.floor(a / b); return a + b if a < 0 else a


def julian(y, m, d):
    if m <= 2: y -= 1; m += 12
    a = math.floor(y / 100); b = 2 - a + math.floor(a / 4)
    return math.floor(365.25 * (y + 4716)) + math.floor(30.6001 * (m + 1)) + d + b - 1524.5


def sun(jd):
    D = jd - 2451545.0
    g = _fix(357.529 + 0.98560028 * D, 360)
    q = _fix(280.459 + 0.98564736 * D, 360)
    L = _fix(q + 1.915 * math.sin(_d2r(g)) + 0.020 * math.sin(_d2r(2 * g)), 360)
    e = 23.439 - 0.00000036 * D
    ra = _r2d(math.atan2(math.cos(_d2r(e)) * math.sin(_d2r(L)), math.cos(_d2r(L)))) / 15
    eqt = q / 15 - _fix(ra, 24)
    eqt = eqt - 24 * round(eqt / 24)  # normalise to (-12, 12]
    decl = _r2d(math.asin(math.sin(_d2r(e)) * math.sin(_d2r(L))))
    return decl, eqt


def _noon(jd0, t, lng, tz):
    _, eqt = sun(jd0 + (t - tz) / 24)
    return 12 + tz - lng / 15 - eqt


def _hour_angle(jd0, t, lat, angle):
    decl, _ = sun(jd0 + t / 24)
    c = (-math.sin(_d2r(angle)) - math.sin(_d2r(lat)) * math.sin(_d2r(decl))) / (math.cos(_d2r(lat)) * math.cos(_d2r(decl)))
    if c < -1 or c > 1: return None
    return _r2d(math.acos(c)) / 15


def times(y, m, d, lat, lng, tz, method='umm_al_qura', adjust=None, ramadan=False):
    """Returns decimal local hours {fajr, sunrise, dhuhr, maghrib, isha} (None if undefined)."""
    fa, ia, imin = METHODS[method]
    jd0 = julian(y, m, d) - lng / (15 * 24)
    res = {}
    for name, angle, sign, guess in (('fajr', fa, -1, 5), ('sunrise', 0.833, -1, 6), ('maghrib', 0.833, 1, 18),
                                      ('isha', ia, 1, 19), ('dhuhr', None, 0, 12)):
        if angle is None and name == 'isha':
            continue
        t = guess
        for _ in range(2):  # refine at the event time
            noon = _noon(jd0, t, lng, tz)
            if name == 'dhuhr':
                t = noon; continue
            ha = _hour_angle(jd0, t - tz, lat, angle)
            if ha is None: t = None; break
            t = noon + sign * ha
        res[name] = t
    adjust = adjust or {}
    out = {k: (None if v is None else v + adjust.get(k, 0) / 60) for k, v in res.items()}
    if imin is not None:  # fixed interval after the (adjusted) maghrib
        mins = 120 if ramadan else imin
        out['isha'] = None if out['maghrib'] is None else out['maghrib'] + (mins + adjust.get('isha', 0)) / 60
    return out


def hhmm(h):
    if h is None: return None
    mins = int(dround(h * 60)) % (24 * 60)
    return f'{mins // 60:02d}:{mins % 60:02d}'


# ---------------------------------------------------------------- day plan
HIGH_RISK = {'diabetes_insulin', 'kidney_disease', 'pregnancy_or_breastfeeding', 'heart_disease', 'eating_disorder_history',
             'frequent_medication'}


def plan_day(fajr, maghrib, isha, fluids_ml, *, fasting=True, level='beginner', age=30, screening='ok',
             risk=(), sleep_at=23.5, goal='fitness'):
    """All times in decimal hours. Returns windows, meals, hydration and flags."""
    flags = sorted(set(risk) & HIGH_RISK)
    if age >= 65: flags.append('age_65_plus')
    consult = bool(flags) or screening != 'ok'
    out = {'fasting': fasting, 'consult_doctor': consult, 'flags': flags}
    if not fasting:
        out.update(windows=[], meals=None, hydration=None, volume_factor=1.0, rpe_cap=None)
        return out
    windows = []
    if not consult and level != 'beginner':
        windows.append({'id': 'pre_iftar', 'start': maghrib - 75 / 60, 'end': maghrib - 15 / 60, 'rpe_cap': 6,
                        'max_min': 45, 'types': ['low_intensity_cardio', 'mobility', 'technique']})
    windows.append({'id': 'post_iftar', 'start': maghrib + 2.0, 'end': maghrib + 3.5, 'rpe_cap': 6 if consult else 8,
                    'max_min': 45 if consult else 60, 'types': ['strength', 'cardio', 'mobility']})
    if isha is not None and isha + 1.5 + 1.0 <= sleep_at:
        windows.append({'id': 'post_taraweeh', 'start': isha + 1.5, 'end': min(isha + 2.5, sleep_at - 1.0),
                        'rpe_cap': 7, 'max_min': 45, 'types': ['strength', 'mobility']})
    recommended = 'post_iftar'
    meals = {'iftar': {'time': maghrib, 'share': 0.40, 'start_with': ['water', 'dates']},
             'post_taraweeh_snack': {'time': (isha + 1.0) if isha is not None else maghrib + 3, 'share': 0.20},
             'suhoor': {'time': fajr - 45 / 60, 'share': 0.40, 'stop_eating': fajr - 10 / 60}}
    # hydration: 500 ml at iftar, 500 ml at suhoor, rest every hour iftar+1h → sleep (≤ 1000 ml/h)
    slots = []
    t = maghrib + 1.0
    while t <= sleep_at - 0.25:
        slots.append(t); t += 1.0
    rest = max(0.0, fluids_ml - 1000)
    per = 0.0 if not slots else min(1000.0, rest / len(slots))
    per = dround(per / 50) * 50
    sched = [{'time': maghrib, 'ml': 500}] + [{'time': s, 'ml': per} for s in slots if per > 0] + [{'time': fajr - 45 / 60, 'ml': 500}]
    total = sum(x['ml'] for x in sched)
    out.update(windows=windows, recommended=recommended, meals=meals,
               hydration={'schedule': sched, 'total_ml': total, 'target_ml': fluids_ml,
                          'covered_pct': dround(total / fluids_ml * 100) if fluids_ml else None},
               volume_factor=0.8, rpe_cap=8, hiit_allowed=False,
               fasting_hours=dround((maghrib - fajr) * 10) / 10)
    return out
