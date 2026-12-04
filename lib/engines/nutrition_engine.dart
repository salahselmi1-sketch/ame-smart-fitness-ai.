// AME Nutrition Engine — logging totals, meal-plan builder, cost, shopping
// list and recipe nutrition. Photo recognition only produces SUGGESTIONS;
// portion weight is always confirmed/edited by the user.
import 'dart:math' as math;

class Food {
  final String id, nameAr, nameEn, group;
  final double kcal, protein, carb, fat, servingG; // per 100 g (serving in g)
  final List<String> allergens, labels;
  final double? pricePerKg;
  final String? barcode;
  final bool approx;
  const Food({
    required this.id,
    required this.nameAr,
    required this.nameEn,
    required this.group,
    required this.kcal,
    required this.protein,
    required this.carb,
    required this.fat,
    required this.servingG,
    this.allergens = const [],
    this.labels = const [],
    this.pricePerKg,
    this.barcode,
    this.approx = false,
  });
  factory Food.fromJson(Map<String, dynamic> j) => Food(
        id: j['id'] as String,
        nameAr: j['name_ar'] as String,
        nameEn: j['name_en'] as String,
        group: j['group'] as String? ?? 'other',
        kcal: (j['kcal'] as num).toDouble(),
        protein: (j['protein'] as num).toDouble(),
        carb: (j['carb'] as num).toDouble(),
        fat: (j['fat'] as num).toDouble(),
        servingG: (j['serving_g'] as num? ?? 100).toDouble(),
        allergens: ((j['allergens'] as List?) ?? const []).cast<String>(),
        labels: ((j['labels'] as List?) ?? const []).cast<String>(),
        pricePerKg: (j['price_per_kg'] as num?)?.toDouble(),
        barcode: j['barcode'] as String?,
        approx: j['approx'] == true,
      );
  Map<String, dynamic> toJson() => {
        'id': id,
        'name_ar': nameAr,
        'name_en': nameEn,
        'group': group,
        'kcal': kcal,
        'protein': protein,
        'carb': carb,
        'fat': fat,
        'serving_g': servingG,
        'allergens': allergens,
        'labels': labels,
        'price_per_kg': pricePerKg,
        'barcode': barcode,
        'approx': approx,
      };
}

class Nutrients {
  final double kcal, protein, carb, fat, cost;
  const Nutrients(this.kcal, this.protein, this.carb, this.fat, [this.cost = 0]);
  static const zero = Nutrients(0, 0, 0, 0, 0);
  Nutrients operator +(Nutrients o) => Nutrients(kcal + o.kcal, protein + o.protein,
      carb + o.carb, fat + o.fat, cost + o.cost);
  Nutrients scale(double f) =>
      Nutrients(kcal * f, protein * f, carb * f, fat * f, cost * f);
  Nutrients rounded() => Nutrients(_r(kcal), _r(protein), _r(carb), _r(fat), _r2(cost));
  static double _r(double v) => (v * 10).roundToDouble() / 10;
  static double _r2(double v) => (v * 100).roundToDouble() / 100;
  Map<String, dynamic> toJson() =>
      {'kcal': kcal, 'protein': protein, 'carb': carb, 'fat': fat, 'cost': cost};
}

class NutritionEngine {
  final Map<String, Food> foods;
  NutritionEngine(List<Food> list) : foods = {for (final f in list) f.id: f};

  static Nutrients forGrams(Food f, double grams) {
    final k = grams / 100.0;
    final cost = f.pricePerKg == null ? 0.0 : f.pricePerKg! * grams / 1000.0;
    return Nutrients(f.kcal * k, f.protein * k, f.carb * k, f.fat * k, cost);
  }

  /// Sum of logged items: list of {food_id, grams}.
  Nutrients total(List<Map<String, dynamic>> items) {
    var t = Nutrients.zero;
    for (final it in items) {
      final f = foods[it['food_id']];
      if (f == null) continue;
      t = t + forGrams(f, (it['grams'] as num).toDouble());
    }
    return t.rounded();
  }

  /// Recipe nutrition per serving.
  Nutrients recipePerServing(List<Map<String, dynamic>> ingredients, int servings) {
    if (servings <= 0) throw ArgumentError('servings must be > 0');
    return total(ingredients).scale(1 / servings).rounded();
  }

  /// Suggestions from on-device image labels — NEVER a weight estimate.
  /// Returns candidate foods with the default serving for the user to confirm.
  List<Map<String, dynamic>> suggestFromLabels(List<String> labels) {
    final lower = labels.map((e) => e.toLowerCase()).toSet();
    final out = <Map<String, dynamic>>[];
    for (final f in foods.values) {
      final hit = f.labels.where((l) => lower.contains(l)).toList();
      if (hit.isNotEmpty) {
        out.add({'food_id': f.id, 'matched': hit, 'suggested_grams': f.servingG});
      }
    }
    out.sort((a, b) => (b['matched'] as List).length.compareTo((a['matched'] as List).length));
    return out.take(6).toList();
  }

  Food? byBarcode(String code) {
    for (final f in foods.values) {
      if (f.barcode == code) return f;
    }
    return null;
  }

  static const mealSplit = {'breakfast': 0.25, 'lunch': 0.35, 'dinner': 0.30, 'snack': 0.10};

  /// Ramadan: iftar 40% (start with water + dates, then soup), a light meal
  /// after taraweeh 20%, suhoor 40% with slow carbohydrates and protein.
  static const ramadanSplit = {'iftar': 0.40, 'post_taraweeh_snack': 0.20, 'suhoor': 0.40};

  static const _mealProtein = {
    'breakfast': ['egg', 'labneh', 'greek_yogurt', 'cottage', 'ful_cooked', 'hummus', 'white_cheese'],
    'lunch': ['chicken_breast', 'lentils_cooked', 'beef_lean', 'fish_white', 'chicken_thigh', 'chickpeas_cooked', 'tuna_water'],
    'dinner': ['tuna_water', 'egg', 'chicken_breast', 'sardines_oil', 'cottage', 'lentils_cooked', 'greek_yogurt'],
    'snack': ['greek_yogurt', 'almonds', 'peanuts', 'yogurt_whole', 'milk_lowfat'],
    'iftar': ['chicken_breast', 'fish_white', 'beef_lean', 'chicken_thigh', 'lentils_cooked', 'chickpeas_cooked'],
    'post_taraweeh_snack': ['greek_yogurt', 'yogurt_whole', 'milk_lowfat', 'almonds', 'ayran'],
    'suhoor': ['egg', 'labneh', 'greek_yogurt', 'ful_cooked', 'cottage', 'white_cheese', 'hummus'],
  };
  static const _mealCarb = {
    'breakfast': ['pita_wholewheat', 'oats', 'pita_white'],
    'lunch': ['rice_cooked', 'bulgur_cooked', 'potato_boiled', 'freekeh_dry', 'pasta_cooked', 'sweet_potato'],
    'dinner': ['pita_wholewheat', 'potato_boiled', 'bulgur_cooked', 'sweet_potato'],
    'snack': ['banana', 'dates', 'apple', 'orange'],
    'iftar': ['rice_cooked', 'bulgur_cooked', 'freekeh_dry', 'potato_boiled', 'sweet_potato'],
    'post_taraweeh_snack': ['banana', 'apple', 'orange', 'watermelon'],
    'suhoor': ['oats', 'pita_wholewheat', 'bulgur_cooked'],
  };
  static const _mealVeg = ['salad_mixed', 'cucumber', 'tomato', 'zucchini', 'spinach', 'carrot', 'eggplant'];
  static const _suhoorVeg = ['cucumber', 'tomato', 'salad_mixed']; // water-rich
  static const _fatSources = ['olive_oil', 'tahini', 'olives'];
  static const _soups = ['lentil_soup', 'freekeh_soup'];
  static const _leanProtein = ['greek_yogurt', 'cottage', 'chicken_breast', 'tuna_water', 'egg'];
  /// Main meals where a traditional dish may replace protein + carb.
  static const _dishMeals = {'lunch', 'iftar'};

  bool _ok(Food f, Set<String> allergies, Set<String> excluded, Set<String>? available) {
    if (excluded.contains(f.id)) return false;
    if (available != null && !available.contains(f.id)) return false;
    return f.allergens.toSet().intersection(allergies).isEmpty;
  }

  /// Build a day of meals that approximately meets [target] macros.
  /// [dayIndex] rotates choices for variety; [economical] prefers lower cost
  /// per gram of protein when prices exist. [ramadan] switches to iftar /
  /// post-taraweeh / suhoor. [localDishes] lets a traditional dish (group
  /// "dish") form the main meal on alternate days.
  Map<String, dynamic> buildDay({
    required Nutrients target,
    int dayIndex = 0,
    Set<String> allergies = const {},
    Set<String> excluded = const {},
    Set<String>? available,
    bool economical = false,
    bool ramadan = false,
    bool localDishes = false,
  }) {
    final meals = <String, List<Map<String, dynamic>>>{};
    var total = Nutrients.zero;
    final split = ramadan ? ramadanSplit : mealSplit;
    final carbItems = <(String, String)>[]; // (meal, food id) adjustable carb sources
    for (final entry in split.entries) {
      final meal = entry.key;
      final share = entry.value;
      final tP = target.protein * share, tC = target.carb * share, tF = target.fat * share;
      List<Food> cands(List<String> ids) {
        final l = ids.map((i) => foods[i]).whereType<Food>()
            .where((f) => _ok(f, allergies, excluded, available)).toList();
        if (economical) {
          double cpp(Food f) => f.pricePerKg == null
              ? double.infinity
              : f.pricePerKg! / math.max(f.protein + f.carb, 1);
          l.sort((a, b) => cpp(a).compareTo(cpp(b)));
        }
        return l;
      }

      Food? rot(List<Food> l) => l.isEmpty ? null : l[dayIndex % l.length];
      final items = <Map<String, dynamic>>[];
      var mp = Nutrients.zero;
      void add(Food f, double g) {
        g = (g / 5).roundToDouble() * 5;
        if (g < 5) return;
        final i = items.indexWhere((x) => x['food_id'] == f.id);
        if (i >= 0) {
          items[i]['grams'] = (items[i]['grams'] as double) + g;
        } else {
          items.add({'food_id': f.id, 'grams': g});
        }
        mp = mp + forGrams(f, g);
      }

      final isSnack = meal == 'snack' || meal == 'post_taraweeh_snack';
      final proteinFactor = ramadan ? 1.0 : 0.8;
      Food? carbFood;
      if (meal == 'iftar') {
        // Break the fast gently: dates, then a soup.
        final d = foods['dates'];
        if (d != null && _ok(d, allergies, excluded, available)) add(d, 30);
        final soup = rot(cands(_soups));
        if (soup != null) add(soup, 250);
      }
      final dishes = (localDishes && _dishMeals.contains(meal) && dayIndex.isOdd)
          ? foods.values.where((f) => f.group == 'dish' && _ok(f, allergies, excluded, available)).toList()
          : <Food>[];
      if (dishes.isNotEmpty) {
        dishes.sort((a, b) => a.id.compareTo(b.id));
        final dish = dishes[(dayIndex ~/ 2) % dishes.length];
        final bread = foods['pita_wholewheat'];
        if (bread != null && _ok(bread, allergies, excluded, available)) carbFood = bread;
        final kcalLeft = math.max(0.0, target.kcal * share - mp.kcal);
        add(dish, math.min(kcalLeft * 0.75 / (dish.kcal / 100), dish.servingG * 1.5));
        // Top up protein when the dish is protein-light.
        final need = tP - mp.protein;
        if (need > 10) {
          final pf = rot(cands(_mealProtein[meal]!));
          if (pf != null && pf.protein > 0) add(pf, math.min(need / (pf.protein / 100), pf.servingG));
        }
      } else {
        final pf = rot(cands(_mealProtein[meal]!));
        if (pf != null && pf.protein > 0) {
          add(pf, math.min(math.max(0.0, tP * proteinFactor - mp.protein) / (pf.protein / 100), pf.servingG * (isSnack ? 1.5 : 2.5)));
        }
        final cf = rot(cands(_mealCarb[meal]!));
        carbFood = cf;
        if (cf != null && cf.carb > 0) {
          final need = math.max(0.0, tC - mp.carb);
          add(cf, math.min(need / (cf.carb / 100), cf.servingG * 3));
          carbItems.add((meal, cf.id));
        }
      }
      if (!isSnack) {
        final vf = rot(cands(meal == 'suhoor' ? _suhoorVeg : _mealVeg));
        if (vf != null) add(vf, 150);
        final ff = rot(cands(_fatSources));
        if (ff != null && ff.fat > 0) {
          final need = math.max(0.0, tF - mp.fat);
          add(ff, math.min(need / (ff.fat / 100), 30));
          carbItems.add((meal, ff.id)); // added fats are trimmable too
        }
      }
      // Energy fill: close a gap > 10 % of the meal's share with its carb source.
      final gap = target.kcal * share - mp.kcal;
      if (carbFood != null && carbFood.kcal > 0 && gap > target.kcal * share * 0.1) {
        add(carbFood, math.min(gap / (carbFood.kcal / 100), carbFood.servingG * (isSnack ? 1 : 2)));
        if (!carbItems.contains((meal, carbFood.id))) carbItems.add((meal, carbFood.id));
      }
      meals[meal] = items;
      total = total + mp;
    }
    // Day-level protein top-up (< 85 % of target) with a lean, allergy-safe food.
    if (total.protein < target.protein * 0.85) {
      final host = ramadan ? 'suhoor' : 'dinner';
      final lean = _leanProtein.map((i) => foods[i]).whereType<Food>()
          .where((f) => _ok(f, allergies, excluded, available)).toList();
      if (lean.isNotEmpty) {
        final f = lean[dayIndex % lean.length];
        var g = math.min((target.protein - total.protein) / (f.protein / 100), f.servingG * 2);
        g = (g / 5).roundToDouble() * 5;
        if (g >= 5) {
          final items = meals[host]!;
          final i = items.indexWhere((x) => x['food_id'] == f.id);
          if (i >= 0) {
            items[i]['grams'] = (items[i]['grams'] as double) + g;
          } else {
            items.add({'food_id': f.id, 'grams': g});
          }
          total = total + forGrams(f, g);
        }
      }
    }
    // Day-level correction: trim carb sources and added fats (max −60 %) if > 5 % over target.
    final excess = total.kcal - target.kcal * 1.05;
    if (excess > 0 && carbItems.isNotEmpty) {
      var carbKcal = 0.0;
      // Only items that were actually added (portions < 5 g are skipped).
      Map<String, dynamic>? find((String, String) e) {
        final i = meals[e.$1]!.indexWhere((x) => x['food_id'] == e.$2);
        return i < 0 ? null : meals[e.$1]![i];
      }

      for (final e in carbItems) {
        final it = find(e);
        if (it != null) carbKcal += forGrams(foods[e.$2]!, (it['grams'] as num).toDouble()).kcal;
      }
      if (carbKcal > 0) {
        final factor = math.max(0.4, 1 - excess / carbKcal);
        for (final e in carbItems) {
          final it = find(e);
          if (it != null) it['grams'] = ((it['grams'] as num).toDouble() * factor / 5).roundToDouble() * 5;
        }
        total = Nutrients.zero;
        for (final items in meals.values) {
          for (final it in items) {
            total = total + forGrams(foods[it['food_id']]!, (it['grams'] as num).toDouble());
          }
        }
      }
    }
    final t = total.rounded();
    return {
      'meals': meals,
      'ramadan': ramadan,
      'total': t.toJson(),
      'target': target.rounded().toJson(),
      'kcal_deviation_pct': target.kcal == 0
          ? 0
          : ((t.kcal - target.kcal) / target.kcal * 1000).roundToDouble() / 10,
    };
  }

  Map<String, dynamic> buildWeek({
    required Nutrients target,
    Set<String> allergies = const {},
    Set<String> excluded = const {},
    Set<String>? available,
    bool economical = false,
    bool ramadan = false,
    bool localDishes = false,
  }) {
    final days = List.generate(
        7,
        (d) => buildDay(
            target: target,
            dayIndex: d,
            allergies: allergies,
            excluded: excluded,
            available: available,
            economical: economical,
            ramadan: ramadan,
            localDishes: localDishes));
    return {'days': days, 'shopping_list': shoppingList(days), 'cost': costOf(days)};
  }

  /// Aggregate grams per food across days.
  List<Map<String, dynamic>> shoppingList(List<Map<String, dynamic>> days) {
    final agg = <String, double>{};
    for (final d in days) {
      final meals = Map<String, dynamic>.from(d['meals'] as Map);
      for (final items in meals.values) {
        for (final it in (items as List)) {
          agg[it['food_id'] as String] =
              (agg[it['food_id']] ?? 0) + (it['grams'] as num).toDouble();
        }
      }
    }
    final ids = agg.keys.toList()..sort();
    return [
      for (final id in ids)
        {
          'food_id': id,
          'grams': agg[id],
          'cost': foods[id]?.pricePerKg == null ? null : foods[id]!.pricePerKg! * agg[id]! / 1000,
        }
    ];
  }

  /// Cost per day / week / month (30-day projection). Null when no prices.
  Map<String, dynamic> costOf(List<Map<String, dynamic>> days) {
    double sum = 0;
    var priced = 0, unpriced = 0;
    for (final it in shoppingList(days)) {
      if (it['cost'] == null) {
        unpriced++;
      } else {
        priced++;
        sum += it['cost'] as double;
      }
    }
    if (priced == 0) return {'daily': null, 'weekly': null, 'monthly': null, 'unpriced_items': unpriced};
    final daily = sum / days.length;
    double r(double v) => (v * 100).roundToDouble() / 100;
    return {'daily': r(daily), 'weekly': r(daily * 7), 'monthly': r(daily * 30), 'unpriced_items': unpriced};
  }
}
