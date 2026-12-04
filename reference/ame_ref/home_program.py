"""Mirror of lib/engines/home_program_engine.dart."""
import re
from .num import dround

_RANGE = re.compile(r'^\s*(\d+(?:\.\d+)?)\s*(?:[-–]\s*(\d+(?:\.\d+)?))?\s*(s|sec|ث|min|د|دقيقة)?\s*$')
_REPS_HOLD = re.compile(r'^\s*(\d+)\s*[x×]\s*(\d+(?:\.\d+)?)\s*(s|ث)\s*$')


def parse_dose(text):
    if text is None: return None
    m = _REPS_HOLD.match(text)
    if m:
        n = float(m.group(1)); return {'type': 'reps', 'min': n, 'max': n, 'hold_each_s': float(m.group(2))}
    m = _RANGE.match(text)
    if not m: return None
    a = float(m.group(1)); b = a if m.group(2) is None else float(m.group(2)); u = m.group(3)
    t = 'hold' if u in ('s', 'sec', 'ث') else ('time' if u in ('min', 'د', 'دقيقة') else 'reps')
    return {'type': t, 'min': min(a, b), 'max': max(a, b), 'hold_each_s': None}


def completion(item, log):
    d = parse_dose(None if item.get('reps') is None else str(item['reps']))
    sets = float(item.get('sets', 1) or 1)
    if d is None:
        sd = log.get('sets_done') or 0
        return 1.0 if sd >= sets else sd / sets
    if d['type'] == 'hold': return float(log.get('hold_s') or 0) / (sets * d['min'])
    if d['type'] == 'time': return float(log.get('minutes') or 0) / d['min']
    return float(log.get('reps') or 0) / (sets * d['min'])


def _r1(v): return dround(v * 10) / 10


def weekly_report(items, logs, pains=(), days_observed=7, default_days_per_week=5):
    days = max(0, min(7, days_observed))
    per, sp, sd, flags = [], 0, 0, set()
    for it in items:
        dpw = int(it.get('days_per_week', default_days_per_week))
        prescribed = int(dround(dpw * days / 7))
        mine = sorted([l for l in logs if l['exercise_id'] == it['id']], key=lambda l: l['date'])
        by_day = {}
        for l in mine:
            c = completion(it, l)
            if by_day.get(l['date'], -1) < c: by_day[l['date']] = c
        done = sum(1 for c in by_day.values() if c >= 0.8)
        partial = sum(1 for c in by_day.values() if c < 0.8)
        sp += prescribed; sd += min(done, prescribed)
        q = [float(l['quality']) for l in mine if l.get('quality') is not None]
        rom = [float(l['rom_deg']) for l in mine if l.get('rom_deg') is not None]
        cam = sum(1 for l in mine if l.get('source') == 'camera')
        e = {'exercise_id': it['id'], 'prescribed_sessions': prescribed, 'done_sessions': done, 'partial_sessions': partial,
             'adherence_pct': None if prescribed == 0 else _r1(min(done, prescribed) / prescribed * 100),
             'avg_quality': None if not q else _r1(sum(q) / len(q)),
             'quality_first': q[0] if q else None, 'quality_last': q[-1] if q else None,
             'rom_first': rom[0] if rom else None, 'rom_last': rom[-1] if rom else None,
             'camera_verified_pct': None if not mine else _r1(cam / len(mine) * 100)}
        if len(q) >= 2 and q[-1] < q[0] - 15: e['quality_drop'] = True; flags.add('quality_drop')
        if len(rom) >= 2 and rom[-1] < rom[0] - 10: e['rom_decline'] = True; flags.add('rom_decline')
        per.append(e)
    adherence = None if sp == 0 else _r1(sd / sp * 100)
    pv = [int(p['intensity']) for p in pains]
    sps = sorted(pains, key=lambda p: p['date'])
    if not logs: flags.add('no_data')
    if adherence is not None and adherence < 50 and logs: flags.add('low_adherence')
    if any(p >= 7 for p in pv): flags.add('pain_high')
    return {'days_observed': days, 'adherence_pct': adherence, 'sessions_prescribed': sp, 'sessions_done': sd,
            'pain_max': max(pv) if pv else None, 'pain_first': int(sps[0]['intensity']) if sps else None,
            'pain_last': int(sps[-1]['intensity']) if sps else None, 'exercises': per, 'flags': sorted(flags)}
