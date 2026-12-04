"""Mirror of NutritionEngine.total / recipePerServing."""
from .num import dround


def _r(v): return dround(v * 10) / 10
def _r2(v): return dround(v * 100) / 100


def total(foods, items):
    k = p = c = f = cost = 0.0
    for it in items:
        fd = foods.get(it['food_id'])
        if fd is None: continue
        g = float(it['grams']) / 100.0
        k += fd['kcal'] * g; p += fd['protein'] * g; c += fd['carb'] * g; f += fd['fat'] * g
        if fd.get('price_per_kg') is not None:
            cost += fd['price_per_kg'] * float(it['grams']) / 1000.0
    return {'kcal': _r(k), 'protein': _r(p), 'carb': _r(c), 'fat': _r(f), 'cost': _r2(cost)}


def recipe_per_serving(foods, items, servings):
    t = total(foods, items)
    return {k: (_r2 if k == 'cost' else _r)(v / servings) for k, v in t.items()}


# ---------------------------------------------------------------- meal plan (mirror of buildDay)
MEAL_SPLIT = {'breakfast': 0.25, 'lunch': 0.35, 'dinner': 0.30, 'snack': 0.10}
RAMADAN_SPLIT = {'iftar': 0.40, 'post_taraweeh_snack': 0.20, 'suhoor': 0.40}
MEAL_PROTEIN = {
    'breakfast': ['egg', 'labneh', 'greek_yogurt', 'cottage', 'ful_cooked', 'hummus', 'white_cheese'],
    'lunch': ['chicken_breast', 'lentils_cooked', 'beef_lean', 'fish_white', 'chicken_thigh', 'chickpeas_cooked', 'tuna_water'],
    'dinner': ['tuna_water', 'egg', 'chicken_breast', 'sardines_oil', 'cottage', 'lentils_cooked', 'greek_yogurt'],
    'snack': ['greek_yogurt', 'almonds', 'peanuts', 'yogurt_whole', 'milk_lowfat'],
    'iftar': ['chicken_breast', 'fish_white', 'beef_lean', 'chicken_thigh', 'lentils_cooked', 'chickpeas_cooked'],
    'post_taraweeh_snack': ['greek_yogurt', 'yogurt_whole', 'milk_lowfat', 'almonds', 'ayran'],
    'suhoor': ['egg', 'labneh', 'greek_yogurt', 'ful_cooked', 'cottage', 'white_cheese', 'hummus'],
}
MEAL_CARB = {
    'breakfast': ['pita_wholewheat', 'oats', 'pita_white'],
    'lunch': ['rice_cooked', 'bulgur_cooked', 'potato_boiled', 'freekeh_dry', 'pasta_cooked', 'sweet_potato'],
    'dinner': ['pita_wholewheat', 'potato_boiled', 'bulgur_cooked', 'sweet_potato'],
    'snack': ['banana', 'dates', 'apple', 'orange'],
    'iftar': ['rice_cooked', 'bulgur_cooked', 'freekeh_dry', 'potato_boiled', 'sweet_potato'],
    'post_taraweeh_snack': ['banana', 'apple', 'orange', 'watermelon'],
    'suhoor': ['oats', 'pita_wholewheat', 'bulgur_cooked'],
}
VEG = ['salad_mixed', 'cucumber', 'tomato', 'zucchini', 'spinach', 'carrot', 'eggplant']
SUHOOR_VEG = ['cucumber', 'tomato', 'salad_mixed']
FATS = ['olive_oil', 'tahini', 'olives']
SOUPS = ['lentil_soup', 'freekeh_soup']
LEAN = ['greek_yogurt', 'cottage', 'chicken_breast', 'tuna_water', 'egg']


def _for_grams(f, g):
    k = g / 100
    return {'kcal': f['kcal'] * k, 'protein': f['protein'] * k, 'carb': f['carb'] * k, 'fat': f['fat'] * k}


def build_day(foods, target, day_index=0, allergies=(), ramadan=False, local_dishes=False):
    """target = dict(kcal, protein, carb, fat). No economical/available options here."""
    allergies = set(allergies)
    ok = lambda f: not (set(f.get('allergens', [])) & allergies)
    meals, tot = {}, {'kcal': 0.0, 'protein': 0.0, 'carb': 0.0, 'fat': 0.0}
    carb_items = []
    for meal, share in (RAMADAN_SPLIT if ramadan else MEAL_SPLIT).items():
        tP, tC, tF = target['protein'] * share, target['carb'] * share, target['fat'] * share
        cands = lambda ids: [foods[i] for i in ids if i in foods and ok(foods[i])]
        rot = lambda l: l[day_index % len(l)] if l else None
        items, mp = [], {'kcal': 0.0, 'protein': 0.0, 'carb': 0.0, 'fat': 0.0}

        def add(f, g):
            g = dround(g / 5) * 5
            if g < 5: return
            ex = [x for x in items if x['food_id'] == f['id']]
            if ex: ex[0]['grams'] += g
            else: items.append({'food_id': f['id'], 'grams': g})
            for k, v in _for_grams(f, g).items(): mp[k] += v

        is_snack = meal in ('snack', 'post_taraweeh_snack')
        pfac = 1.0 if ramadan else 0.8
        carb_food = None

        if meal == 'iftar':
            if 'dates' in foods and ok(foods['dates']): add(foods['dates'], 30)
            s = rot(cands(SOUPS))
            if s: add(s, 250)
        dishes = sorted([f for f in foods.values() if f['group'] == 'dish' and ok(f)], key=lambda f: f['id']) \
            if (local_dishes and meal in ('lunch', 'iftar') and day_index % 2 == 1) else []
        if dishes:
            dish = dishes[(day_index // 2) % len(dishes)]
            bread = foods.get('pita_wholewheat')
            if bread and ok(bread): carb_food = bread
            left = max(0.0, target['kcal'] * share - mp['kcal'])
            add(dish, min(left * 0.75 / (dish['kcal'] / 100), dish['serving_g'] * 1.5))
            need = tP - mp['protein']
            if need > 10:
                pf = rot(cands(MEAL_PROTEIN[meal]))
                if pf and pf['protein'] > 0: add(pf, min(need / (pf['protein'] / 100), pf['serving_g']))
        else:
            pf = rot(cands(MEAL_PROTEIN[meal]))
            if pf and pf['protein'] > 0:
                add(pf, min(max(0.0, tP * pfac - mp['protein']) / (pf['protein'] / 100), pf['serving_g'] * (1.5 if is_snack else 2.5)))
            cf = rot(cands(MEAL_CARB[meal]))
            carb_food = cf
            if cf and cf['carb'] > 0:
                add(cf, min(max(0.0, tC - mp['carb']) / (cf['carb'] / 100), cf['serving_g'] * 3))
                carb_items.append((meal, cf['id']))
        if not is_snack:
            vf = rot(cands(SUHOOR_VEG if meal == 'suhoor' else VEG))
            if vf: add(vf, 150)
            ff = rot(cands(FATS))
            if ff and ff['fat'] > 0:
                add(ff, min(max(0.0, tF - mp['fat']) / (ff['fat'] / 100), 30))
                carb_items.append((meal, ff['id']))
        gap = target['kcal'] * share - mp['kcal']
        if carb_food and carb_food['kcal'] > 0 and gap > target['kcal'] * share * 0.1:
            add(carb_food, min(gap / (carb_food['kcal'] / 100), carb_food['serving_g'] * (1 if is_snack else 2)))
            if (meal, carb_food['id']) not in carb_items: carb_items.append((meal, carb_food['id']))
        meals[meal] = items
        for k in tot: tot[k] += mp[k]
    if tot['protein'] < target['protein'] * 0.85:
        host = 'suhoor' if ramadan else 'dinner'
        lean = [foods[i] for i in LEAN if i in foods and ok(foods[i])]
        if lean:
            f = lean[day_index % len(lean)]
            g = dround(min((target['protein'] - tot['protein']) / (f['protein'] / 100), f['serving_g'] * 2) / 5) * 5
            if g >= 5:
                ex = [x for x in meals[host] if x['food_id'] == f['id']]
                if ex: ex[0]['grams'] += g
                else: meals[host].append({'food_id': f['id'], 'grams': g})
                for k, v in _for_grams(f, g).items(): tot[k] += v
    excess = tot['kcal'] - target['kcal'] * 1.05
    if excess > 0 and carb_items:
        item = lambda m, i: next((x for x in meals[m] if x['food_id'] == i), None)
        ck = sum(_for_grams(foods[i], item(m, i)['grams'])['kcal'] for m, i in carb_items if item(m, i))
        if ck > 0:
            fac = max(0.4, 1 - excess / ck)
            for m, i in carb_items:
                it = item(m, i)
                if it: it['grams'] = dround(it['grams'] * fac / 5) * 5
            tot = {'kcal': 0.0, 'protein': 0.0, 'carb': 0.0, 'fat': 0.0}
            for its in meals.values():
                for it in its:
                    for k, v in _for_grams(foods[it['food_id']], it['grams']).items(): tot[k] += v
    t = {k: _r(v) for k, v in tot.items()}
    return {'meals': meals, 'total': t,
            'kcal_deviation_pct': 0 if target['kcal'] == 0 else dround((t['kcal'] - target['kcal']) / target['kcal'] * 1000) / 10}
