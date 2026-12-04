"""1:1 mirror of lib/engines/pose/pose_core.dart (RepCounter + fault checks)."""
import math
from .num import dround

MIN_LIKELIHOOD = 0.5


def visible(p, names):
    return all(n in p and p[n][2] >= MIN_LIKELIHOOD for n in names)


def angle_deg(a, b, c):
    v1x, v1y = a[0] - b[0], a[1] - b[1]
    v2x, v2y = c[0] - b[0], c[1] - b[1]
    n1, n2 = math.hypot(v1x, v1y), math.hypot(v2x, v2y)
    if n1 == 0 or n2 == 0: return 0.0
    cos = max(-1.0, min(1.0, (v1x * v2x + v1y * v2y) / (n1 * n2)))
    return math.acos(cos) * 180 / math.pi


def angle_from_vertical(frm, to):
    dx, dy = to[0] - frm[0], to[1] - frm[1]
    return math.atan2(abs(dx), abs(dy)) * 180 / math.pi


def tilt_deg(l, r):
    return math.atan2(r[1] - l[1], r[0] - l[0]) * 180 / math.pi


def side_angle(p, side, joints):
    names = [f'{side}_{j}' for j in joints]
    if not visible(p, names): return None
    return angle_deg(p[names[0]], p[names[1]], p[names[2]])


def joint_angle(p, joints):
    l, r = side_angle(p, 'left', joints), side_angle(p, 'right', joints)
    if l is not None and r is not None: return (l + r) / 2
    return l if l is not None else r


def _mid(p, a, b):
    la, lb = p.get(a), p.get(b)
    if la is None or lb is None: return None
    if la[2] < MIN_LIKELIHOOD or lb[2] < MIN_LIKELIHOOD:
        return la if la[2] >= MIN_LIKELIHOOD else (lb if lb[2] >= MIN_LIKELIHOOD else None)
    return ((la[0] + lb[0]) / 2, (la[1] + lb[1]) / 2, min(la[2], lb[2]))


def _body_line(p, prm, sag):
    for s in ('left', 'right'):
        names = [f'{s}_shoulder', f'{s}_hip', f'{s}_ankle']
        if not visible(p, names): continue
        sh, hip, an = p[names[0]], p[names[1]], p[names[2]]
        if angle_deg(sh, hip, an) >= prm.get('min_deg', 160): return False
        dx = an[0] - sh[0]
        if abs(dx) < 1e-6: return False
        line_y = sh[1] + (an[1] - sh[1]) * (hip[0] - sh[0]) / dx
        below = hip[1] > line_y
        return below if sag else not below
    return None


def _valgus(p, prm):
    if not visible(p, ['left_knee', 'right_knee', 'left_ankle', 'right_ankle']): return None
    kw = abs(p['left_knee'][0] - p['right_knee'][0])
    aw = abs(p['left_ankle'][0] - p['right_ankle'][0])
    if aw < 1e-6: return None
    return kw / aw < prm.get('ratio', 0.8)


def _trunk(p, prm):
    s = _mid(p, 'left_shoulder', 'right_shoulder')
    h = _mid(p, 'left_hip', 'right_hip')
    if s is None or h is None: return None
    return angle_from_vertical(h, s) > prm.get('max_deg', 45)


def _elbow_drift(p, prm):
    for s in ('left', 'right'):
        if visible(p, [f'{s}_shoulder', f'{s}_elbow']):
            return angle_from_vertical(p[f'{s}_shoulder'], p[f'{s}_elbow']) > prm.get('max_deg', 30)
    return None


def _asym(p, prm):
    l, r = side_angle(p, 'left', prm['joints']), side_angle(p, 'right', prm['joints'])
    if l is None or r is None: return None
    return abs(l - r) > prm.get('max_deg', 15)


def _tilt(p, prm):
    if not visible(p, ['left_shoulder', 'right_shoulder']): return None
    t = abs(tilt_deg(p['left_shoulder'], p['right_shoulder']))
    t = 180 - t if t > 90 else t
    return t > prm.get('max_deg', 8)


FAULT_CHECKS = {
    'knee_valgus': _valgus, 'trunk_lean': _trunk,
    'hip_sag': lambda p, prm: _body_line(p, prm, True),
    'hip_pike': lambda p, prm: _body_line(p, prm, False),
    'elbow_drift': _elbow_drift, 'asymmetry': _asym, 'shoulder_tilt': _tilt,
}

HYST, EMA, PERSIST, LOWCONF, RECOVER = 5.0, 0.5, 3, 8, 3


def _r2(v): return dround(v * 100) / 100


class RepCounter:
    def __init__(self, rule_id, rule):
        self.id = rule_id
        self.type = rule.get('type', 'reps')
        self.joints = rule['joints']
        self.direction = rule.get('direction', 'decrease')
        self.start = float(rule.get('start', 160))
        self.target = float(rule.get('target', 100))
        self.min_rep_s = float(rule.get('min_rep_s', 1.0))
        self.hold_range = [float(x) for x in rule.get('hold_range', [0, 180])]
        self.faults = [{'code': f['code'], 'severity': f.get('severity', 'minor'), 'params': f.get('params', {}),
                        'phase': f.get('phase', 'active')} for f in rule.get('faults', [])]
        self.state = 'waitingStart'
        self.reps = 0; self.partials = 0; self.hold = 0.0; self._hold_raw = 0.0
        self.rep_log = []; self.fault_totals = {}; self.fault_events = []
        self._ema = None; self._moving = False; self._reached = False
        self._rep_start = 0; self._rep_start_angle = 0.0; self._extreme = 0.0
        self._rep_faults = set(); self._persist = {}; self._low = 0; self._vis = 0
        self._last = None; self._before_low = 'waitingStart'

    @property
    def s(self): return 1.0 if self.direction == 'decrease' else -1.0

    def resume(self):
        if self.state == 'pausedFault':
            self.state = 'waitingStart'; self._moving = False; self._reached = False
            self._rep_faults.clear(); self._persist.clear()

    def process(self, t, pose):
        ev = []
        dt = 0.0 if self._last is None else (t - self._last) / 1000.0
        self._last = t
        raw = joint_angle(pose, self.joints)
        if raw is None:
            self._vis = 0; self._low += 1
            if self._low >= LOWCONF and self.state != 'pausedLowConfidence':
                self._before_low = 'pausedFault' if self.state == 'pausedFault' else 'waitingStart'
                self.state = 'pausedLowConfidence'
                self._moving = False; self._reached = False; self._rep_faults.clear(); self._persist.clear()
                ev.append('low_confidence')
            return ev
        self._low = 0
        if self.state == 'pausedLowConfidence':
            self._vis += 1
            if self._vis < RECOVER: return ev
            self.state = self._before_low; self._ema = None; ev.append('resumed_visibility')
        self._ema = raw if self._ema is None else EMA * raw + (1 - EMA) * self._ema
        a = self._ema
        if self.state == 'pausedFault': return ev
        if self.type == 'hold':
            self._hold(pose, a, dt, t, ev); return ev
        s = self.s
        if self.state == 'waitingStart':
            if s * a >= s * self.start:
                self.state = 'active'; self._moving = False; ev.append('ready')
            return ev
        if not self._moving and s * a < s * self.start - HYST:
            self._moving = True; self._reached = False; self._rep_start = t
            self._rep_start_angle = a; self._extreme = a; self._rep_faults.clear(); self._persist.clear()
        if self._moving:
            if s * a < s * self._extreme: self._extreme = a
            if s * a <= s * self.target: self._reached = True
            self._check(pose, t, ev, True)
            if self.state == 'pausedFault': return ev
            if s * a >= s * self.start:
                dur = (t - self._rep_start) / 1000.0
                rom = abs(self._rep_start_angle - self._extreme) + abs(a - self._extreme)
                one = rom / 2
                if self._reached:
                    if dur < self.min_rep_s: self._rep_faults.add('too_fast')
                    self.reps += 1
                    q = 100
                    for f in self._rep_faults:
                        fr = [x for x in self.faults if x['code'] == f]
                        q -= 40 if (fr and fr[0]['severity'] == 'major') else 15
                    vel = one * 2 / dur if dur > 0 else 0.0
                    self.rep_log.append({'index': self.reps, 'duration_s': _r2(dur), 'rom_deg': _r2(one),
                                         'velocity_deg_s': _r2(vel), 'quality': max(0, min(100, q)),
                                         'faults': sorted(self._rep_faults)})
                    if 'too_fast' in self._rep_faults:
                        self.fault_totals['too_fast'] = self.fault_totals.get('too_fast', 0) + 1
                        ev.append('fault:too_fast')
                    ev.append('rep')
                else:
                    self.partials += 1
                    self.fault_totals['incomplete_rom'] = self.fault_totals.get('incomplete_rom', 0) + 1
                    ev += ['partial', 'fault:incomplete_rom']
                self._moving = False
        else:
            self._check(pose, t, ev, False)
        return ev

    def _hold(self, pose, a, dt, t, ev):
        if self.state == 'waitingStart':
            if self.hold_range[0] <= a <= self.hold_range[1]:
                self.state = 'active'; ev.append('ready')
            return
        self._check(pose, t, ev, True)
        if self.state == 'pausedFault': return
        if self.hold_range[0] <= a <= self.hold_range[1]:
            self._hold_raw += dt
            self.hold = _r2(self._hold_raw)

    def _check(self, pose, t, ev, active):
        for f in self.faults:
            if f['phase'] == 'active' and not active: continue
            chk = FAULT_CHECKS.get(f['code'])
            if chk is None: continue
            res = chk(pose, f['params'])
            if res is True:
                self._persist[f['code']] = self._persist.get(f['code'], 0) + 1
                if self._persist[f['code']] == PERSIST and f['code'] not in self._rep_faults:
                    self._rep_faults.add(f['code'])
                    self.fault_totals[f['code']] = self.fault_totals.get(f['code'], 0) + 1
                    self.fault_events.append(f"{f['code']}@{t}")
                    ev.append('fault:' + f['code'])
                    if f['severity'] == 'major':
                        self.state = 'pausedFault'; ev.append('paused_fault')
                        self._moving = False; self._reached = False
                        return
            else:
                self._persist[f['code']] = 0
