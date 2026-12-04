"""Ramadan engine + Ramadan/local-dish meal plans."""
import json, pathlib, sys
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1]))
import pytest
from ame_ref.ramadan import times, hhmm, plan_day
from ame_ref.nutrition import build_day

ROOT = pathlib.Path(__file__).resolve().parents[2]
FOODS = {f['id']: f for f in json.loads((ROOT / 'assets/data/foods.json').read_text())['foods']}
HEBRON = (31.5326, 35.0998)

# Published Hebron timetable (timesprayer.com, Umm al-Qura, UTC+3 DST), 2026.
PUBLISHED = {
    (2026, 8, 30): ('04:47', '06:14', '12:40', '19:06', '20:36'),
    (2026, 9, 1): ('04:49', '06:15', '12:40', '19:04', '20:34'),
    (2026, 9, 5): ('04:52', '06:18', '12:38', '18:59', '20:29'),
    (2026, 9, 10): ('04:56', '06:21', '12:37', '18:52', '20:22'),
}


def mins(s): h, m = s.split(':'); return int(h) * 60 + int(m)


@pytest.mark.parametrize('date,pub', PUBLISHED.items())
def test_prayer_times_match_published_hebron_table(date, pub):
    r = times(*date, *HEBRON, 3, 'umm_al_qura')
    got = [hhmm(r[k]) for k in ('fajr', 'sunrise', 'dhuhr', 'maghrib', 'isha')]
    assert all(abs(mins(g) - mins(p)) <= 1 for g, p in zip(got, pub)), (got, pub)


def test_ramadan_isha_and_adjustments():
    a = times(2027, 2, 20, *HEBRON, 2)
    b = times(2027, 2, 20, *HEBRON, 2, ramadan=True, adjust={'maghrib': 2, 'fajr': -3})
    assert round((b['isha'] - b['maghrib']) * 60) == 120 and round((a['isha'] - a['maghrib']) * 60) == 90
    assert round((b['maghrib'] - a['maghrib']) * 60) == 2 and round((b['fajr'] - a['fajr']) * 60) == -3


def test_order_and_extreme_latitude():
    r = times(2027, 2, 20, *HEBRON, 2, 'mwl')
    assert r['fajr'] < r['sunrise'] < r['dhuhr'] < r['maghrib'] < r['isha']
    polar = times(2027, 6, 21, 69.6, 18.9, 2, 'mwl')  # Tromsø midsummer: no sunset/fajr
    assert polar['maghrib'] is None and polar['fajr'] is None


def test_plan_day_rules():
    healthy = plan_day(4.75, 17.5, 19.5, 2800, level='intermediate')
    ids = [w['id'] for w in healthy['windows']]
    assert ids == ['pre_iftar', 'post_iftar', 'post_taraweeh'] and healthy['recommended'] == 'post_iftar'
    assert healthy['windows'][0]['rpe_cap'] == 6 and healthy['hiit_allowed'] is False
    assert healthy['volume_factor'] == 0.8 and healthy['fasting_hours'] == 12.8
    beginner = plan_day(4.75, 17.5, 19.5, 2800)
    assert 'pre_iftar' not in [w['id'] for w in beginner['windows']]
    risky = plan_day(4.75, 17.5, 19.5, 2800, level='advanced', risk={'diabetes_insulin'})
    assert risky['consult_doctor'] and [w['id'] for w in risky['windows']][0] == 'post_iftar'
    assert risky['windows'][0]['rpe_cap'] == 6
    assert plan_day(4.75, 17.5, 19.5, 2800, age=70)['flags'] == ['age_65_plus']
    assert plan_day(4.75, 17.5, 19.5, 2800, fasting=False)['windows'] == []


def test_hydration_schedule():
    p = plan_day(4.75, 17.5, 19.5, 2800)
    sch = p['hydration']['schedule']
    assert sch[0]['ml'] == 500 and sch[-1]['ml'] == 500
    assert all(x['ml'] <= 1000 for x in sch)
    assert abs(p['hydration']['total_ml'] - 2800) <= 50 * len(sch)
    big = plan_day(4.75, 19.5, 21.0, 9000, sleep_at=22.5)  # unrealistic need, short night
    assert all(x['ml'] <= 1000 for x in big['hydration']['schedule']) and big['hydration']['covered_pct'] < 100


TARGETS = [{'kcal': 2000, 'protein': 130, 'carb': 220, 'fat': 62}, {'kcal': 1600, 'protein': 140, 'carb': 150, 'fat': 48},
           {'kcal': 2700, 'protein': 125, 'carb': 360, 'fat': 80}, {'kcal': 2200, 'protein': 90, 'carb': 290, 'fat': 70}]


def test_meal_plans_accuracy():
    devs, prot = [], []
    for tg in TARGETS:
        for ram in (False, True):
            for dish in (False, True):
                for d in range(7):
                    r = build_day(FOODS, tg, d, ramadan=ram, local_dishes=dish)
                    devs.append(abs(r['kcal_deviation_pct']))
                    prot.append(r['total']['protein'] / tg['protein'])
    assert sum(x <= 10 for x in devs) / len(devs) >= 0.9
    assert sum(x >= 0.85 for x in prot) / len(prot) >= 0.9


def test_ramadan_structure_and_dishes():
    r = build_day(FOODS, TARGETS[0], 1, ramadan=True, local_dishes=True)
    assert list(r['meals']) == ['iftar', 'post_taraweeh_snack', 'suhoor']
    iftar = [i['food_id'] for i in r['meals']['iftar']]
    assert iftar[0] == 'dates' and iftar[1] in ('lentil_soup', 'freekeh_soup')
    assert any(FOODS[i]['group'] == 'dish' for i in iftar)
    week = [build_day(FOODS, TARGETS[0], d, local_dishes=True) for d in range(7)]
    used = {i['food_id'] for w in week for i in w['meals']['lunch'] if FOODS[i['food_id']]['group'] == 'dish'}
    assert len(used) >= 2  # variety


def test_allergies_respected_with_dishes():
    for allergy in ('gluten', 'dairy', 'sesame'):
        for d in range(7):
            r = build_day(FOODS, TARGETS[0], d, allergies={allergy}, ramadan=d % 2 == 0, local_dishes=True)
            for items in r['meals'].values():
                assert all(allergy not in FOODS[i['food_id']]['allergens'] for i in items)


def test_local_dishes_energy_consistent():
    for f in FOODS.values():
        at = 4 * f['protein'] + 4 * f['carb'] + 9 * f['fat']
        assert abs(at - f['kcal']) <= max(25, 0.15 * f['kcal']), f['id']
