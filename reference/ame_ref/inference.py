"""Mirror of lib/engines/inference_engine.dart."""
from .num import dround


def eval_cond(c, m):
    if 'all' in c: return all(eval_cond(x, m) for x in c['all'])
    if 'any' in c: return any(eval_cond(x, m) for x in c['any'])
    if 'not' in c: return not eval_cond(c['not'], m)
    key, op = c['metric'], c['op']
    if op == 'exists': return m.get(key) is not None
    v = m.get(key)
    if v is None: return False
    t = c.get('value')
    if op == '==': return v == t
    if op == '!=': return v != t
    if op == 'in': return v in t
    if isinstance(v, bool) or isinstance(t, bool) or not isinstance(v, (int, float)) or not isinstance(t, (int, float)):
        return False
    return {'>': v > t, '>=': v >= t, '<': v < t, '<=': v <= t}.get(op, False)


def _collect(c, out):
    for k in ('all', 'any'):
        if isinstance(c.get(k), list):
            for x in c[k]: _collect(x, out)
    if isinstance(c.get('not'), dict): _collect(c['not'], out)
    if isinstance(c.get('metric'), str): out.add(c['metric'])


def run(rules, metrics):
    out = []
    for r in rules:
        if r.get('enabled') is False: continue
        if not eval_cond(r['when'], metrics): continue
        used = set()
        _collect(r['when'], used)
        used |= set(r.get('evidence', []))
        evidence = {k: metrics[k] for k in used if metrics.get(k) is not None}
        missing = sorted(k for k in used if metrics.get(k) is None)
        base = float(r.get('confidence_base', 0.6))
        comp = 1.0 if not used else len(evidence) / len(used)
        conf = dround(base * comp * 100) / 100
        out.append({'rule_id': r['id'], 'action': r['action'], 'priority': int(r.get('priority', 1)),
                    'confidence': conf, 'missing': missing, 'evidence_keys': sorted(evidence)})
    out.sort(key=lambda x: (-x['priority'], x['rule_id']))
    return out
