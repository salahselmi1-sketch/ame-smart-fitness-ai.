"""Independent checks of the reference implementation against hand-computed
values from the published formulas, plus by-construction pose scenarios."""
import json, os, sys, pathlib, math
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1]))
import pytest
from ame_ref import calc, safety, inference, progress, nutrition, rehab, synth
from ame_ref.rep_counter import RepCounter, angle_deg, joint_angle
from ame_ref.num import dround

ROOT = pathlib.Path(__file__).resolve().parents[2]
POSE_RULES = json.loads((ROOT / 'assets/data/pose_rules.json').read_text())['rules']
RULES = json.loads((ROOT / 'assets/data/rules.json').read_text())['rules']


# ---------------- formulas (hand-computed)
def test_dart_rounding_half_away_from_zero():
    assert dround(2.5) == 3 and dround(-2.5) == -3 and dround(0.5) == 1  # Python round() would give 2, -2, 0

def test_bmi():
    assert calc.bmi(70, 175) == (22.9, 'normal')          # 70 / 1.75² = 22.857
    assert calc.bmi(95, 170)[1] == 'obese_1'               # 32.87
    assert calc.bmi(45, 172) == (15.2, 'underweight')
    with pytest.raises(ValueError): calc.bmi(0, 170)

def test_mifflin():
    assert calc.bmr_mifflin('male', 80, 180, 30) == 1780    # 800 + 1125 − 150 + 5
    assert calc.bmr_mifflin('female', 60, 165, 45) == 1245  # 600 + 1031.25 − 225 − 161 = 1245.25

def test_katch_and_tdee():
    assert calc.bmr_katch(80, 20) == 1752                  # 370 + 21.6×64 = 1752.4
    assert calc.tdee(1780, 'light') == 2448                # 1780 × 1.375 = 2447.5 → 2448 (half away)
    assert calc.tdee(1780, 'sedentary') == 2136

def test_target_calories_floor_and_surplus():
    assert calc.target_calories(2448, 1780, 'male', 'deficit') == 1958          # 2448 × 0.8 = 1958.4
    assert calc.target_calories(1500, 1250, 'female', 'deficit') == 1250        # floor = max(BMR, 1200)
    assert calc.target_calories(2448, 1780, 'male', 'surplus', 'beginner') == 2693  # ×1.10 = 2692.8
    assert calc.target_calories(2448, 1780, 'male', 'surplus', 'advanced') == 2570  # ×1.05 = 2570.4

def test_macros():
    m = calc.macros(1958, 80, 180, 'loseWeight', 30)
    assert m['protein_g'] == 160                            # 2.0 g/kg
    assert m['fat_g'] == 59                                 # 1958×0.27/9 = 58.74
    assert m['carb_g'] == dround((1958 - 640 - 531) / 4)    # 196.75 → 197
    obese = calc.macros(1800, 120, 165, 'burnFat', 40)
    assert 'protein_on_reference_weight' in obese['notes']
    assert obese['protein_g'] == dround(2.0 * 25 * 1.65 ** 2)  # 136.125 → 136
    low = calc.macros(900, 90, 180, 'strength', 30)
    assert 'fat_raised_to_minimum' in low['notes'] and low['fat_g'] == 54

def test_one_rm():
    assert calc.epley(100, 5) == 116.7                      # 100 × (1 + 5/30)
    assert calc.brzycki(100, 5) == 112.5                    # 100 × 36/32
    assert calc.estimate_1rm(100, 5, 0) == dround((116.7 + 112.5) / 2 * 10) / 10
    assert calc.estimate_1rm(40, 10, 3) is None             # 13 reps-to-failure → unreliable
    assert calc.estimate_1rm(80, 1, 0) == 80

def test_misc():
    assert calc.activity_kcal(5.0, 70, 30) == 183.8         # 5×3.5×70/200×30 = 183.75
    assert calc.fluids_ml(80, 1) == 3300
    assert calc.adherence_pct(10, 8) == 100.0 and calc.adherence_pct(3, 0) == 0.0
    assert calc.goal_progress_pct(90, 85, 80) == 50.0
    assert calc.goal_progress_pct(90, 95, 80) == 0.0        # moved away → clamped
    assert calc.weekly_weight_change_kg(-500) == -0.45
    assert abs(calc.linear_slope([0, 1, 2, 3], [80, 79.5, 79.1, 78.4]) - (-0.52)) < 1e-9
    assert calc.volume_load([[10, 60], [8, 62.5], [6, 65]]) == 1490.0

# ---------------- safety
def test_screening():
    assert safety.screen({}, 30) == ('ok', [])
    assert safety.screen({}, 70) == ('caution', ['age_65_plus'])
    assert safety.screen({'heart_condition': True}, 40)[0] == 'needsClearance'
    assert safety.screen({'bone_joint_problem': True}, 35)[0] == 'caution'

def test_emergency_and_pain():
    assert safety.symptoms(['dizziness', 'sudden_neuro']) == ('emergency', ['sudden_neuro'])
    assert safety.symptoms(['nausea'])[0] == 'ok'
    assert [safety.pain(i, t) for i, t in [(2, 'dull'), (5, 'dull'), (7, 'dull'), (1, 'sharp')]] == ['ok', 'caution', 'stop', 'stop']

def test_hiit_gating_and_rehab_approval():
    assert safety.hiit_allowed('ok', 'intermediate', 30, [])
    assert not safety.hiit_allowed('ok', 'beginner', 30, [])
    assert not safety.hiit_allowed('ok', 'advanced', 62, [])
    assert not safety.hiit_allowed('ok', 'advanced', 30, ['hypertension'])
    assert not safety.rehab_protocol_usable('high', None)
    assert safety.rehab_protocol_usable('high', 'pt:3')

# ---------------- inference
def test_missing_metric_never_fires():
    assert inference.run(RULES, {'goal': 'fitness'}) == []

def test_pain_rule_top_priority_and_explained():
    out = inference.run(RULES, {'goal': 'fitness', 'pain_max_7d': 6, 'pain_exercise': 'squat_bw', 'fatigue_avg_3d': 8.5})
    assert out[0]['rule_id'] == 'pain_reported'
    assert 'pain_max_7d' in out[0]['evidence_keys']
    assert all(0 <= r['confidence'] <= 1 for r in out)

def test_confidence_scales_with_completeness():
    r = [{'id': 'x', 'when': {'metric': 'a', 'op': '>', 'value': 1}, 'evidence': ['a', 'b'], 'action': 'z',
          'confidence_base': 0.8, 'text_ar': '', 'text_en': ''}]
    assert inference.run(r, {'a': 2})[0]['confidence'] == 0.4
    assert inference.run(r, {'a': 2, 'b': 0})[0]['confidence'] == 0.8
    r[0]['enabled'] = False
    assert inference.run(r, {'a': 2, 'b': 0}) == []

def test_operators():
    m = {'n': 5, 'g': 'loseWeight', 'flag': True}
    E = inference.eval_cond
    assert E({'metric': 'n', 'op': '>=', 'value': 5}, m) and not E({'metric': 'n', 'op': '>', 'value': 5}, m)
    assert E({'metric': 'g', 'op': 'in', 'value': ['loseWeight']}, m)
    assert E({'not': {'metric': 'missing', 'op': '>', 'value': 1}}, m)
    assert E({'metric': 'flag', 'op': '==', 'value': True}, m)
    assert not E({'metric': 'g', 'op': '>', 'value': 1}, m)  # type mismatch → false
    assert E({'any': [{'metric': 'n', 'op': '<', 'value': 0}, {'metric': 'n', 'op': 'exists'}]}, m)

# ---------------- readiness / nutrition / rehab
def test_readiness():
    assert progress.readiness(sleep_h=8, fatigue=1, soreness=1, stress=1) == 100
    assert progress.readiness() is None
    # sleep 5h → 71.43 × .4 ; fatigue 8 → 22.2 × .25 ...
    v = progress.readiness(sleep_h=5, fatigue=8, soreness=7, stress=6)
    exp = (5 / 7 * 100 * .4 + (2 / 9 * 100) * .25 + (3 / 9 * 100) * .2 + (4 / 9 * 100) * .15) / 1.0
    assert v == dround(exp)
    assert progress.readiness(sleep_h=8, fatigue=1, rhr=70, rhr_base=60) == 90

def test_nutrition_scaling():
    foods = {'a': {'kcal': 200, 'protein': 10, 'carb': 20, 'fat': 5, 'price_per_kg': 10}}
    t = nutrition.total(foods, [{'food_id': 'a', 'grams': 150}, {'food_id': 'x', 'grams': 100}])
    assert t == {'kcal': 300.0, 'protein': 15.0, 'carb': 30.0, 'fat': 7.5, 'cost': 1.5}
    assert nutrition.recipe_per_serving(foods, [{'food_id': 'a', 'grams': 400}], 4)['kcal'] == 200.0

def test_rehab_progress():
    c = {'sessions_planned': 4, 'sessions': [{'pain': 6, 'goal_scores': {'a': 20}, 'stop_flag': False},
                                              {'pain': 2, 'goal_scores': {'a': 60}, 'stop_flag': True}]}
    p = rehab.progress(c)
    assert p['completion_pct'] == 50.0 and p['goal_attainment_change'] == 40.0 and p['stop_flags'] == 1

# ---------------- pose (by construction)
def run(rule, frames, actions=()):
    rc = RepCounter(rule, POSE_RULES[rule]); ev = []
    acts = list(actions)
    for f in frames:
        while acts and acts[0][0] <= f['t']:
            acts.pop(0)[1](rc)
        ev += rc.process(f['t'], f['pose'])
    return rc, ev

def test_angle_math():
    assert abs(angle_deg((0, 0), (0, 1), (1, 1)) - 90) < 1e-9
    assert abs(angle_deg((0, 0), (0, 1), (0, 2)) - 180) < 1e-9
    for a in (172, 120, 85):
        assert abs(joint_angle(synth.squat_frame(a), ['hip', 'knee', 'ankle']) - a) < 1e-3

@pytest.mark.parametrize('n', [1, 3, 5, 8])
def test_squat_counts_exact_reps(n):
    f, _ = synth.squat_sequence(n)
    rc, _ = run('squat', f)
    assert rc.reps == n and rc.partials == 0 and rc.fault_totals == {}

def test_partial_reps_not_counted():
    f, _ = synth.squat_sequence(3, bottom=120)
    rc, ev = run('squat', f)
    assert rc.reps == 0 and rc.partials == 3 and 'partial' in ev

def test_too_fast_flagged_but_counted():
    f, _ = synth.squat_sequence(3, seconds=0.6)
    rc, _ = run('squat', f)
    assert rc.reps == 3 and rc.fault_totals.get('too_fast') == 3
    assert all(r['quality'] == 85 for r in rc.rep_log)

def test_major_fault_pauses_until_resume_and_start_position():
    f, _ = synth.squat_sequence(4, valgus_rep=1)
    rc, ev = run('squat', f)  # never resumed
    assert rc.state == 'pausedFault' and rc.reps == 1 and 'paused_fault' in ev
    first_bad = next(x['t'] for x in f if x['pose']['left_knee'][0] != 0.4)
    rc2, ev2 = run('squat', f, actions=[(first_bad + 1600, lambda r: r.resume())])
    assert rc2.reps == 3 and rc2.fault_totals == {'knee_valgus': 1}
    assert ev2.count('ready') == 2   # start position re-verified after resume

def test_low_confidence_pauses_analysis():
    f, _ = synth.squat_sequence(3, lowconf_rep=1)
    rc, ev = run('squat', f)
    assert 'low_confidence' in ev and 'resumed_visibility' in ev and rc.reps == 2

def test_plank_hold_time_accurate():
    f = [{'t': i * 33, 'pose': synth.plank_frame()} for i in range(int(10000 / 33) + 1)]
    rc, _ = run('plank', f)
    assert abs(rc.hold - 10.0) < 0.05

def test_plank_sag_stops_timer():
    f = [{'t': i * 33, 'pose': synth.plank_frame(sag=0.09 if i * 33 > 5000 else 0)} for i in range(300)]
    rc, ev = run('plank', f)
    assert rc.state == 'pausedFault' and 4.9 < rc.hold < 5.2

def test_vectors_file_matches_reference():
    """Guard: committed vectors must equal a fresh reference run."""
    vec = json.loads((ROOT / 'test_vectors/pose_vectors.json').read_text())
    for v in vec:
        acts = [(a['t'], (lambda r: r.resume())) for a in v['actions']]
        rc, _ = run(v['rule_id'], v['frames'], acts)
        assert rc.reps == v['expected']['reps'], v['name']
        assert rc.state == v['expected']['final_state'], v['name']
