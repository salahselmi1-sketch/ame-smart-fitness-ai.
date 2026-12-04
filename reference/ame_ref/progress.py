"""Mirror of ProgressEngine.readiness (lib/engines/progress_engine.dart)."""
from .num import dround


def readiness(sleep_h=None, fatigue=None, soreness=None, stress=None, rhr=None, rhr_base=None):
    parts, w = [], []
    if sleep_h is not None:
        s = sleep_h
        score = 100.0 if 7 <= s <= 9 else (s / 7 * 100 if s < 7 else 90.0)
        parts.append(min(max(score, 0), 100)); w.append(0.40)
    for v, wt in ((fatigue, 0.25), (soreness, 0.20), (stress, 0.15)):
        if v is not None:
            parts.append(min(max((10 - v) / 9 * 100, 0), 100)); w.append(wt)
    if not parts: return None
    r = sum(p * x for p, x in zip(parts, w)) / sum(w)
    if rhr is not None and rhr_base is not None and rhr - rhr_base > 7:
        r -= 10
    return dround(min(max(r, 0), 100))
