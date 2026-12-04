"""Deterministic synthetic pose sequences (image coords, y down) for tests.
Each frame: {name: [x, y, likelihood]}. Designed so the expected rep counts
are known by construction (e.g. N full squat cycles = N reps)."""
import math

FPS_MS = 33


def _side(cx, sign, knee_deg, lik=0.95, knee_in=0.0):
    """One leg + shoulder. Shin is vertical; the thigh is rotated by the knee
    angle in the image plane so the 2D hip-knee-ankle angle == knee_deg."""
    ankle = (cx + sign * 0.10, 0.90)
    knee = (ankle[0] - sign * knee_in, 0.70)
    th = math.radians(knee_deg)
    hip = (knee[0] + sign * 0.20 * math.sin(th), knee[1] + 0.20 * math.cos(th))
    sh = (hip[0], hip[1] - 0.30)
    return {'{s}_ankle': ankle, '{s}_knee': knee, '{s}_hip': hip, '{s}_shoulder': sh}, lik


def squat_frame(knee_deg, lik=0.95, valgus=False):
    p = {}
    for side, sign in (('left', -1), ('right', 1)):
        pts, l = _side(0.5, sign, knee_deg, lik, knee_in=0.06 if valgus else 0.0)
        for k, v in pts.items():
            p[k.replace('{s}', side)] = [round(v[0], 6), round(v[1], 6), l]
    return p


def cycle(top, bottom, seconds):
    n = max(2, int(seconds * 1000 / FPS_MS))
    return [top - (top - bottom) * (1 - math.cos(2 * math.pi * i / n)) / 2 for i in range(n)]


def squat_sequence(reps, bottom=85, seconds=2.0, valgus_rep=None, lowconf_rep=None, hold_top=10):
    frames, t = [], 0
    for _ in range(hold_top):
        frames.append({'t': t, 'pose': squat_frame(172)}); t += FPS_MS
    for r in range(reps):
        angs = cycle(172, bottom, seconds)
        for i, a in enumerate(angs):
            bad = valgus_rep == r and a < 130
            lik = 0.1 if (lowconf_rep == r and 0.3 < i / len(angs) < 0.8) else 0.95
            frames.append({'t': t, 'pose': squat_frame(a, lik=lik, valgus=bad)}); t += FPS_MS
        for _ in range(5):
            frames.append({'t': t, 'pose': squat_frame(172)}); t += FPS_MS
    return frames, t


def plank_frame(sag=0.0, lik=0.95):
    p = {}
    for side in ('left', 'right'):
        p[f'{side}_shoulder'] = [0.30, 0.60, lik]
        p[f'{side}_hip'] = [0.55, round(0.61 + sag, 6), lik]
        p[f'{side}_ankle'] = [0.85, 0.63, lik]
    return p


def pushup_frame(elbow_deg, sag=0.0, lik=0.95):
    th = math.radians(elbow_deg)
    w = (0.30, 0.80); e = (0.30, 0.65)
    s = (e[0] + 0.15 * math.sin(th), e[1] + 0.15 * math.cos(th))
    h = (s[0] + 0.30, s[1] + 0.02 + sag)
    a = (s[0] + 0.60, s[1] + 0.05)
    p = {}
    for side in ('left', 'right'):
        for n, v in (('wrist', w), ('elbow', e), ('shoulder', s), ('hip', h), ('ankle', a)):
            p[f'{side}_{n}'] = [round(v[0], 6), round(v[1], 6), lik]
    return p
