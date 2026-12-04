"""Mirror of RehabEngine.progress."""
from .num import dround


def progress(case):
    s = case.get('sessions', [])
    planned = int(case.get('sessions_planned', 0) or 0)

    def avg(m):
        g = m.get('goal_scores') or {}
        return None if not g else sum(float(v) for v in g.values()) / len(g)

    r1 = lambda v: dround(v * 10) / 10
    first = avg(s[0]) if s else None
    last = avg(s[-1]) if s else None
    return {
        'sessions_done': len(s), 'sessions_planned': planned,
        'completion_pct': None if planned == 0 else r1(len(s) / planned * 100),
        'goal_attainment_latest': None if last is None else r1(last),
        'goal_attainment_change': None if first is None or last is None else r1(last - first),
        'pain_first': s[0]['pain'] if s else None, 'pain_latest': s[-1]['pain'] if s else None,
        'stop_flags': sum(1 for x in s if x.get('stop_flag')),
    }
