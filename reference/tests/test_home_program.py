import pathlib, sys
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1]))
from ame_ref.home_program import parse_dose, completion, weekly_report


def test_parse_dose():
    assert parse_dose('10-12') == {'type': 'reps', 'min': 10, 'max': 12, 'hold_each_s': None}
    assert parse_dose('8')['min'] == 8
    assert parse_dose('20-30 s')['type'] == 'hold' and parse_dose('20 s')['min'] == 20
    assert parse_dose('3-5 min') == {'type': 'time', 'min': 3, 'max': 5, 'hold_each_s': None}
    assert parse_dose('10 × 5 s') == {'type': 'reps', 'min': 10, 'max': 10, 'hold_each_s': 5}
    assert parse_dose('12–10')['min'] == 10           # en dash, reversed
    assert parse_dose('as tolerated') is None


def test_completion():
    it = {'id': 'x', 'sets': 2, 'reps': '10-12'}
    assert completion(it, {'reps': 20}) == 1.0 and completion(it, {'reps': 15}) == 0.75
    assert completion({'sets': 3, 'reps': '20-30 s'}, {'hold_s': 45}) == 0.75
    assert completion({'sets': 1, 'reps': '3-5 min'}, {'minutes': 4}) > 1
    assert completion({'sets': 2, 'reps': 'free'}, {'sets_done': 2}) == 1.0


ITEMS = [{'id': 'glute_bridge', 'sets': 2, 'reps': '10-12', 'days_per_week': 5},
         {'id': 'plank', 'sets': 3, 'reps': '20-30 s', 'days_per_week': 3}]


def test_weekly_report_adherence_and_flags():
    logs = [{'date': f'2027-01-0{d}', 'exercise_id': 'glute_bridge', 'reps': 20, 'quality': q, 'rom_deg': r, 'source': 'camera'}
            for d, q, r in [(1, 90, 60), (2, 85, 58), (3, 70, 45), (4, 70, 44)]]
    logs += [{'date': '2027-01-04', 'exercise_id': 'glute_bridge', 'reps': 10, 'source': 'manual'},  # same day, lower → best kept
             {'date': '2027-01-02', 'exercise_id': 'plank', 'hold_s': 40, 'source': 'manual'}]       # 40/60 → partial
    r = weekly_report(ITEMS, logs, pains=[{'date': '2027-01-01', 'intensity': 2}, {'date': '2027-01-04', 'intensity': 7}])
    gb, pl = r['exercises']
    assert gb['prescribed_sessions'] == 5 and gb['done_sessions'] == 4 and gb['adherence_pct'] == 80.0
    assert pl['prescribed_sessions'] == 3 and pl['done_sessions'] == 0 and pl['partial_sessions'] == 1
    assert r['sessions_prescribed'] == 8 and r['sessions_done'] == 4 and r['adherence_pct'] == 50.0
    assert gb['quality_drop'] and gb['rom_decline'] and gb['camera_verified_pct'] == 80.0
    assert r['flags'] == ['pain_high', 'quality_drop', 'rom_decline'] and r['pain_first'] == 2 and r['pain_last'] == 7


def test_partial_week_and_no_data():
    r = weekly_report(ITEMS, [], days_observed=3)
    assert r['exercises'][0]['prescribed_sessions'] == 2   # 5×3/7 = 2.14
    assert r['exercises'][1]['prescribed_sessions'] == 1   # 3×3/7 = 1.29
    assert r['flags'] == ['no_data'] and r['adherence_pct'] == 0.0


def test_extra_sessions_do_not_exceed_100():
    logs = [{'date': f'2027-01-0{d}', 'exercise_id': 'plank', 'hold_s': 90} for d in range(1, 8)]
    r = weekly_report(ITEMS[1:], logs)
    assert r['exercises'][0]['done_sessions'] == 7 and r['exercises'][0]['adherence_pct'] == 100.0 and r['adherence_pct'] == 100.0
