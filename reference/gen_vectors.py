#!/usr/bin/env python3
"""Generate shared test vectors from the reference implementation.
Output: ../test_vectors/*.json — consumed by test/*_vectors_test.dart.
Run:  python3 reference/gen_vectors.py"""
import json, os, sys, pathlib
sys.path.insert(0, os.path.dirname(__file__))
from ame_ref import calc, safety, inference, progress, nutrition, rehab
from ame_ref.rep_counter import RepCounter
from ame_ref import synth

ROOT = pathlib.Path(__file__).resolve().parent.parent
DATA = ROOT / 'assets' / 'data'
OUT = ROOT / 'test_vectors'
OUT.mkdir(exist_ok=True)


def dump(name, obj):
    (OUT / name).write_text(json.dumps(obj, ensure_ascii=False, indent=1))
    print('wrote', name, len(json.dumps(obj)) // 1024, 'KB')


# ------------------------------------------------------------------ calc
cases = []
def add(fn, args, res): cases.append({'fn': fn, 'args': args, 'expected': res})
for kg, cm in [(70, 175), (50, 160), (95, 170), (130, 165), (45, 172)]:
    v, c = calc.bmi(kg, cm); add('bmi', [kg, cm], {'bmi': v, 'category': c})
for sex, kg, cm, age in [('male', 80, 180, 30), ('female', 60, 165, 45), ('male', 100, 175, 70), ('female', 52, 158, 22)]:
    add('bmr_mifflin', [sex, kg, cm, age], calc.bmr_mifflin(sex, kg, cm, age))
    add('bmr_harris', [sex, kg, cm, age], calc.bmr_harris(sex, kg, cm, age))
for kg, bf in [(80, 20), (60, 30)]: add('bmr_katch', [kg, bf], calc.bmr_katch(kg, bf))
for b, lv in [(1780, 'sedentary'), (1780, 'light'), (1400, 'moderate'), (1600, 'very'), (1900, 'extreme')]:
    add('tdee', [b, lv], calc.tdee(b, lv))
for td, b, sex, mode, lvl in [(2448, 1780, 'male', 'deficit', 'beginner'), (1650, 1300, 'female', 'deficit', 'beginner'),
                              (2448, 1780, 'male', 'surplus', 'beginner'), (2448, 1780, 'male', 'surplus', 'advanced'),
                              (2000, 1400, 'female', 'maintenance', 'beginner'), (1500, 1250, 'female', 'deficit', 'beginner')]:
    add('target_calories', [td, b, sex, mode, lvl], calc.target_calories(td, b, sex, mode, lvl))
for kcal, kg, cm, goal, age in [(1958, 80, 180, 'loseWeight', 30), (2693, 70, 175, 'buildMuscle', 25),
                                (1800, 120, 165, 'burnFat', 40), (2000, 70, 170, 'fitness', 70), (900, 90, 180, 'strength', 30)]:
    add('macros', [kcal, kg, cm, goal, age], calc.macros(kcal, kg, cm, goal, age))
for kg, h in [(70, 0), (80, 1), (60, 1.5)]: add('fluids_ml', [kg, h], calc.fluids_ml(kg, h))
for met, kg, mn in [(5.0, 70, 30), (3.5, 82.5, 45), (8.3, 60, 20)]: add('activity_kcal', [met, kg, mn], calc.activity_kcal(met, kg, mn))
for load, reps, rir in [(100, 5, 0), (60, 8, 2), (40, 10, 3), (80, 1, 0), (50, 3, 1)]:
    add('estimate_1rm', [load, reps, rir], calc.estimate_1rm(load, reps, rir))
for load, reps in [(100, 5), (60, 10)]:
    add('epley', [load, reps], calc.epley(load, reps)); add('brzycki', [load, reps], calc.brzycki(load, reps))
for d, p in [(7, 8), (0, 3), (10, 8), (3, 0)]: add('adherence_pct', [d, p], calc.adherence_pct(d, p))
for s0, c0, t0 in [(90, 85, 80), (90, 95, 80), (60, 65, 70), (70, 70, 70)]: add('goal_progress_pct', [s0, c0, t0], calc.goal_progress_pct(s0, c0, t0))
add('linear_slope', [[0, 1, 2, 3], [80, 79.5, 79.1, 78.4]], calc.linear_slope([0, 1, 2, 3], [80, 79.5, 79.1, 78.4]))
add('weekly_weight_change_kg', [-500], calc.weekly_weight_change_kg(-500))
add('waist_to_height', [90, 175], calc.waist_to_height(90, 175))
add('session_load', [7, 45], calc.session_load(7, 45))
add('volume_load', [[[10, 60], [8, 62.5], [6, 65]]], calc.volume_load([[10, 60], [8, 62.5], [6, 65]]))
add('intensity_pct', [80, 100], calc.intensity_pct(80, 100))
dump('calc_vectors.json', cases)

# ------------------------------------------------------------------ safety
sv = []
for ans, age in [({}, 30), ({}, 70), ({'heart_condition': True}, 40), ({'bone_joint_problem': True}, 35),
                 ({'pregnant': True}, 29), ({'uncontrolled_bp': True, 'other_chronic': True}, 55), ({'recent_surgery': True}, 25)]:
    lvl, reasons = safety.screen(ans, age)
    sv.append({'fn': 'screen', 'answers': ans, 'age': age, 'level': lvl, 'reasons': reasons})
for s in [['chest_pain'], ['nausea'], [], ['dizziness', 'sudden_neuro']]:
    lvl, r = safety.symptoms(s); sv.append({'fn': 'symptoms', 'symptoms': s, 'level': lvl, 'reasons': r})
for i, tp in [(2, 'dull'), (5, 'dull'), (7, 'dull'), (3, 'sharp'), (0, 'numbness')]:
    sv.append({'fn': 'pain', 'intensity': i, 'type': tp, 'level': safety.pain(i, tp)})
for sc, lv, age, cond in [('ok', 'intermediate', 30, []), ('ok', 'beginner', 30, []), ('caution', 'advanced', 30, []),
                          ('ok', 'advanced', 62, []), ('ok', 'advanced', 30, ['hypertension'])]:
    sv.append({'fn': 'hiit', 'screening': sc, 'level': lv, 'age': age, 'conditions': cond, 'allowed': safety.hiit_allowed(sc, lv, age, cond)})
for risk, by in [('high', None), ('high', 'pt:1'), ('moderate', None)]:
    sv.append({'fn': 'rehab_usable', 'risk': risk, 'approved_by': by, 'usable': safety.rehab_protocol_usable(risk, by)})
dump('safety_vectors.json', sv)

# ------------------------------------------------------------------ inference (real asset rules)
rules = json.loads((DATA / 'rules.json').read_text())['rules']
scen = {
    'empty': {'goal': 'fitness'},
    'pain_and_fatigue': {'goal': 'fitness', 'pain_max_7d': 6, 'pain_exercise': 'squat_bw', 'fatigue_avg_3d': 8.5, 'readiness': 35, 'avg_sleep_h_7d': 5.2},
    'plateau': {'goal': 'loseWeight', 'weight_entries_21d': 6, 'weight_change_pct_21d': 0.1, 'adherence_pct_14d': 90, 'meal_log_days_14d': 3},
    'too_fast_loss': {'goal': 'burnFat', 'weight_entries_21d': 8, 'weight_change_pct_21d': -4.5, 'weight_rate_pct_week': -1.6},
    'progress_ready_missing_fatigue': {'goal': 'buildMuscle', 'top_set_success': True, 'e1rm_trend_pct_week': 1.2, 'readiness': 80, 'adherence_pct_14d': 95},
    'progress_ready': {'goal': 'buildMuscle', 'top_set_success': True, 'fatigue_avg_3d': 3, 'e1rm_trend_pct_week': 1.2, 'adherence_pct_14d': 95},
    'progress_blocked_by_pain': {'goal': 'buildMuscle', 'top_set_success': True, 'fatigue_avg_3d': 3, 'pain_max_7d': 5, 'pain_exercise': 'goblet_squat'},
    'faults': {'goal': 'fitness', 'max_fault_repeats_14d': 6, 'fault_exercise': 'squat_bw', 'fault_code': 'knee_valgus'},
    'low_adherence_protein': {'goal': 'buildMuscle', 'adherence_pct_14d': 30, 'sessions_planned_14d': 6, 'avg_protein_vs_target_pct_14d': 60, 'meal_log_days_14d': 10},
    'imbalance_equipment': {'goal': 'fitness', 'push_pull_ratio': 2.4, 'missing_equipment_count': 3},
}
iv = [{'name': k, 'metrics': m, 'expected': inference.run(rules, m)} for k, m in scen.items()]
dump('inference_vectors.json', iv)

# ------------------------------------------------------------------ readiness
rv = []
for a in [dict(sleep_h=8, fatigue=2, soreness=2, stress=2), dict(sleep_h=5, fatigue=8, soreness=7, stress=6),
          dict(sleep_h=10), dict(fatigue=5), dict(sleep_h=7.5, fatigue=3, soreness=3, stress=3, rhr=70, rhr_base=60), {}]:
    rv.append({'args': a, 'expected': progress.readiness(**a)})
dump('readiness_vectors.json', rv)

# ------------------------------------------------------------------ nutrition (real foods)
foods = {f['id']: f for f in json.loads((DATA / 'foods.json').read_text())['foods']}
ids = list(foods)[:8]
nv = [{'items': [{'food_id': ids[0], 'grams': 150}, {'food_id': ids[1], 'grams': 80}]},
      {'items': [{'food_id': i, 'grams': 35 + 10 * n} for n, i in enumerate(ids)]},
      {'items': [{'food_id': 'unknown_food', 'grams': 100}]}]
for v in nv: v['expected'] = nutrition.total(foods, v['items'])
nv.append({'items': nv[1]['items'], 'servings': 4, 'expected': nutrition.recipe_per_serving(foods, nv[1]['items'], 4)})
dump('nutrition_vectors.json', nv)

# ------------------------------------------------------------------ rehab progress
case = {'sessions_planned': 8, 'sessions': [
    {'pain': 5, 'goal_scores': {'a': 20, 'b': 40}, 'stop_flag': False},
    {'pain': 7, 'goal_scores': {'a': 30, 'b': 45}, 'stop_flag': True},
    {'pain': 3, 'goal_scores': {'a': 60, 'b': 70}, 'stop_flag': False}]}
dump('rehab_vectors.json', [{'case': case, 'expected': rehab.progress(case)}, {'case': {'sessions_planned': 0, 'sessions': []}, 'expected': rehab.progress({'sessions_planned': 0, 'sessions': []})}])

# ------------------------------------------------------------------ pose
pose_rules = json.loads((DATA / 'pose_rules.json').read_text())['rules']


def run_seq(rule_id, frames, actions=()):
    rc = RepCounter(rule_id, pose_rules[rule_id])
    events = []
    acts = sorted(actions, key=lambda a: a['t'])
    ai = 0
    for fr in frames:
        while ai < len(acts) and acts[ai]['t'] <= fr['t']:
            if acts[ai]['do'] == 'resume': rc.resume()
            ai += 1
        for e in rc.process(fr['t'], fr['pose']):
            events.append([fr['t'], e])
    return {'reps': rc.reps, 'partials': rc.partials, 'hold_s': rc.hold, 'faults': rc.fault_totals,
            'final_state': rc.state, 'events': events, 'rep_log': rc.rep_log}


pv = []
def scenario(name, rule_id, frames, actions=(), note=''):
    pv.append({'name': name, 'rule_id': rule_id, 'note': note, 'actions': list(actions), 'frames': frames,
               'expected': run_seq(rule_id, frames, actions)})

f, _ = synth.squat_sequence(5); scenario('squat_clean_5', 'squat', f, note='5 full cycles 172→85→172 → 5 reps')
f1, t1 = synth.squat_sequence(2)
f2, _ = synth.squat_sequence(2, bottom=120, hold_top=3)
f = f1 + [{'t': x['t'] + t1, 'pose': x['pose']} for x in f2]
scenario('squat_2_full_2_partial', 'squat', f, note='2 reps to 85°, 2 to 120° (target 100°) → 2 reps, 2 partials')
f, _ = synth.squat_sequence(3, seconds=0.6); scenario('squat_too_fast', 'squat', f, note='0.6 s reps < min 1.2 s → too_fast')
f, t = synth.squat_sequence(4, valgus_rep=1)
pause_t = next(x['t'] for x in f if x['pose']['left_knee'][0] != 0.4)  # first valgus frame
scenario('squat_valgus_resume', 'squat', f, actions=[{'t': pause_t + 1600, 'do': 'resume'}],
         note='valgus in rep 2 → paused (major); resume after correction; counting resumes only from start position')
f, _ = synth.squat_sequence(3, lowconf_rep=1); scenario('squat_low_confidence', 'squat', f, note='body hidden mid rep 2 → analysis paused')
f = [{'t': i * synth.FPS_MS, 'pose': synth.plank_frame()} for i in range(int(10000 / synth.FPS_MS) + 1)]
scenario('plank_hold_10s', 'plank', f, note='straight body line 10 s → ~10 s hold')
f = [{'t': i * synth.FPS_MS, 'pose': synth.plank_frame(sag=0.09 if i * synth.FPS_MS > 5000 else 0.0)} for i in range(300)]
scenario('plank_sag', 'plank', f, note='hips sag after 5 s → hip_sag major → paused')
fr, t = [], 0
for _ in range(10): fr.append({'t': t, 'pose': synth.pushup_frame(168)}); t += synth.FPS_MS
for r in range(4):
    for a in synth.cycle(168, 85, 1.8): fr.append({'t': t, 'pose': synth.pushup_frame(a)}); t += synth.FPS_MS
scenario('pushup_clean_4', 'push_up', fr, note='4 push-ups 168→85 → 4 reps')
fr2 = [{'t': x['t'], 'pose': synth.pushup_frame(168, sag=0.08) if x['t'] > 3000 else x['pose']} for x in fr]
scenario('pushup_hip_sag', 'push_up', fr2, note='hips drop after 3 s → paused')
dump('pose_vectors.json', pv)

# ------------------------------------------------------------------ security interop (deterministic salts)
import base64
sys.path.insert(0, str(ROOT / 'tools')); sys.path.insert(0, str(ROOT / 'server'))
from decrypt_backup import encrypt
from app.security import hash_secret
clear = json.dumps({'schema': 1, 'users': [{'id': 1, 'name': 'اختبار'}]}, ensure_ascii=False).encode()
dump('security_vectors.json', {
    'pbkdf2': [{'secret': '246810', 'stored': hash_secret('246810', salt=bytes(range(16)), iterations=1000)},
               {'secret': 'كلمة-سر', 'stored': hash_secret('كلمة-سر', salt=b'\x01' * 16, iterations=2000)}],
    'backup': {'password': 'backup-pass-1', 'blob_b64': base64.b64encode(encrypt(clear, 'backup-pass-1', bytes(range(16)), bytes(range(100, 112)))).decode(),
               'clear': clear.decode()}})

# ------------------------------------------------------------------ Ramadan (prayer times + day plan)
from ame_ref import ramadan as rm
rv = []
for (y, mo, d, lat, lng, tz, meth, ram, adj) in [
        (2026, 9, 1, 31.5326, 35.0998, 3, 'umm_al_qura', False, {}), (2027, 2, 20, 31.5326, 35.0998, 2, 'umm_al_qura', True, {}),
        (2027, 2, 20, 31.9454, 35.9284, 2, 'jordan', True, {'fajr': -2, 'maghrib': 3}), (2027, 3, 1, 30.0444, 31.2357, 2, 'egypt', True, {}),
        (2027, 3, 5, 21.3891, 39.8579, 3, 'umm_al_qura', True, {}), (2027, 6, 21, 69.6, 18.9, 2, 'mwl', False, {}),
        (2030, 1, 15, 33.8938, 35.5018, 2, 'mwl', False, {}), (2026, 12, 3, 31.5017, 34.4668, 2, 'isna', False, {})]:
    rv.append({'fn': 'times', 'args': [y, mo, d, lat, lng, tz], 'method': meth, 'ramadan': ram, 'adjust': adj,
               'expected': rm.times(y, mo, d, lat, lng, tz, meth, adj, ramadan=ram)})
for kw in [dict(fajr=4.75, maghrib=17.5, isha=19.5, fluids_ml=2800), dict(fajr=4.75, maghrib=17.5, isha=19.5, fluids_ml=2800, level='intermediate'),
           dict(fajr=4.1, maghrib=19.2, isha=21.2, fluids_ml=3300, level='advanced', risk=['kidney_disease']),
           dict(fajr=4.75, maghrib=17.5, isha=19.5, fluids_ml=2500, age=70), dict(fajr=4.75, maghrib=17.5, isha=19.5, fluids_ml=2500, fasting=False),
           dict(fajr=3.6, maghrib=20.4, isha=22.4, fluids_ml=3800, level='advanced', sleep_at=23.0), dict(fajr=4.75, maghrib=17.5, isha=None, fluids_ml=2600, screening='caution')]:
    args = {k: v for k, v in kw.items() if k not in ('fajr', 'maghrib', 'isha', 'fluids_ml')}
    rv.append({'fn': 'plan_day', 'args': kw, 'expected': rm.plan_day(kw['fajr'], kw['maghrib'], kw['isha'], kw['fluids_ml'], **args)})
dump('ramadan_vectors.json', rv)

# ------------------------------------------------------------------ meal plans (exact items)
from ame_ref.nutrition import build_day
mv = []
for tg in ({'kcal': 2000, 'protein': 130, 'carb': 220, 'fat': 62}, {'kcal': 1600, 'protein': 140, 'carb': 150, 'fat': 48}):
    for d in range(4):
        for ram, dish, allg in [(False, False, []), (True, False, []), (False, True, []), (True, True, ['gluten'])]:
            mv.append({'target': tg, 'day': d, 'ramadan': ram, 'local_dishes': dish, 'allergies': allg,
                       'expected': build_day(foods, tg, d, allergies=allg, ramadan=ram, local_dishes=dish)})
dump('mealplan_vectors.json', mv)

# ------------------------------------------------------------------ home program
from ame_ref import home_program as hp
hv = {'doses': [[t, hp.parse_dose(t)] for t in ['10-12', '8', '20-30 s', '20 s', '3-5 min', '10 × 5 s', '12–10', 'as tolerated', '15 ث']],
      'reports': []}
items = [{'id': 'glute_bridge', 'sets': 2, 'reps': '10-12', 'days_per_week': 5},
         {'id': 'plank', 'sets': 3, 'reps': '20-30 s', 'days_per_week': 3},
         {'id': 'walk', 'sets': 1, 'reps': '3-5 min'}, {'id': 'free', 'sets': 2, 'reps': 'as tolerated', 'days_per_week': 2}]
logs = [{'date': f'2027-01-0{d}', 'exercise_id': 'glute_bridge', 'reps': 18 + d, 'quality': 95 - 6 * d, 'rom_deg': 62 - 3 * d, 'source': 'camera'} for d in range(1, 6)]
logs += [{'date': '2027-01-02', 'exercise_id': 'plank', 'hold_s': 40, 'source': 'manual'}, {'date': '2027-01-05', 'exercise_id': 'plank', 'hold_s': 75, 'source': 'camera', 'quality': 88}]
logs += [{'date': f'2027-01-0{d}', 'exercise_id': 'walk', 'minutes': 2 + d, 'source': 'manual'} for d in (1, 3, 6)]
logs += [{'date': '2027-01-03', 'exercise_id': 'free', 'sets_done': 1}, {'date': '2027-01-06', 'exercise_id': 'free', 'sets_done': 2}]
pains = [{'date': '2027-01-01', 'intensity': 3}, {'date': '2027-01-05', 'intensity': 5}]
for days, lg, pn in [(7, logs, pains), (4, logs[:4], []), (7, [], []), (2, logs, [{'date': '2027-01-02', 'intensity': 8}])]:
    hv['reports'].append({'items': items, 'logs': lg, 'pains': pn, 'days': days,
                          'expected': hp.weekly_report(items, lg, pn, days)})
dump('home_program_vectors.json', hv)
