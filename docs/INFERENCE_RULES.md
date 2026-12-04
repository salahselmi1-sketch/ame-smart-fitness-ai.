# قواعد الاستنتاج — Inference rules

> مولَّد تلقائياً من `assets/data/rules.json` بواسطة `tools/gen_rules_doc.py`. لا تعدّله يدوياً.

## آلية العمل

- كل قاعدة = شرط (`when`) + إجراء (`action`) + نص عربي/إنجليزي + أولوية + ثقة أساسية.
- **المؤشر المفقود يجعل الشرط خاطئاً** — النظام لا يخمّن أبداً.
- الثقة = `confidence_base` × (نسبة المؤشرات المتوفرة من قائمة الأدلة)، مقرّبة لمنزلتين.
- يُعرض للمستخدم: السبب، والبيانات المستخدمة وقيمها، والبيانات الناقصة، ودرجة الثقة.
- الترتيب: الأولوية تنازلياً ثم معرّف القاعدة.
- المالك يعدّل القواعد من لوحة التحكم (مع التحقق، الإصدارات، الاعتماد، والتراجع). الذكاء الاصطناعي لا يستطيع تعديلها.
- الإجراءات القابلة للتطبيق على الخطة بعد موافقة المستخدم: `deload_or_rest`، `regress_exercise`، `stop_exercise_refer`، `reorganize_plan`. بقية الإجراءات إرشادية.

## القواعد

### `pain_reported` — أولوية 100 — ثقة أساسية 0.95

- **الشرط:** `pain_max_7d` >= 4
- **الإجراء:** `stop_exercise_refer`
- **الأدلة المعروضة:** `pain_max_7d`, `pain_exercise`
- **النص:** تم تسجيل ألم بدرجة 4 أو أكثر خلال الأيام السبعة الماضية. تم إيقاف التمرين المرتبط بالألم مؤقتاً، ويُنصح بمراجعة المختص قبل العودة إليه.
- *EN:* Pain ≥ 4/10 was logged in the last 7 days. The related exercise is paused; consult a specialist before resuming.

### `excessive_fatigue` — أولوية 90 — ثقة أساسية 0.8

- **الشرط:** (`fatigue_avg_3d` >= 7) **أو** (`readiness` < 40)
- **الإجراء:** `deload_or_rest`
- **الأدلة المعروضة:** `fatigue_avg_3d`, `readiness`, `avg_sleep_h_7d`
- **النص:** مستوى التعب مرتفع أو الجاهزية منخفضة. يُقترح يوم راحة أو جلسة حركة خفيفة، وتخفيض حجم التدريب 30–40% لعدة أيام.
- *EN:* Fatigue is high or readiness low. Take a rest/mobility day and reduce training volume by 30–40% for a few days.

### `ramadan_dehydration_risk` — أولوية 85 — ثقة أساسية 0.75

- **الشرط:** (`ramadan_active` == true) **و** (`ramadan_water_pct_3d` < 70)
- **الإجراء:** `hydration_plan`
- **الأدلة المعروضة:** `ramadan_water_pct_3d`
- **النص:** شربك للماء بين الإفطار والسحور أقل من 70% من احتياجك التقديري. وزّع الماء على دفعات كل ساعة بعد الإفطار، وتجنب التمرين قبل الإفطار حتى يتحسن.
- *EN:* Your water between iftar and suhoor is under 70% of your estimated need. Spread water hourly after iftar and avoid pre-iftar training until it improves.

### `ramadan_fasted_intensity_high` — أولوية 80 — ثقة أساسية 0.8

- **الشرط:** (`ramadan_active` == true) **و** (`ramadan_fasted_rpe_max_7d` >= 8)
- **الإجراء:** `deload_or_rest`
- **الأدلة المعروضة:** `ramadan_fasted_rpe_max_7d`
- **النص:** سجّلت جلسة شاقة (RPE ≥ 8) وأنت صائم. أثناء الصيام اجعل الشدة خفيفة (RPE ≤ 6)، وانقل التمارين الشاقة إلى ما بعد الإفطار.
- *EN:* You logged a hard session (RPE ≥ 8) while fasting. Keep fasted training easy (RPE ≤ 6) and move hard work to after iftar.

### `repeated_faults` — أولوية 75 — ثقة أساسية 0.8

- **الشرط:** `max_fault_repeats_14d` >= 3
- **الإجراء:** `regress_exercise`
- **الأدلة المعروضة:** `max_fault_repeats_14d`, `fault_exercise`, `fault_code`
- **النص:** يتكرر نفس الخطأ الحركي في هذا التمرين. يُقترح تخفيف الصعوبة أو الحمل، أو استخدام بديل أسهل حتى يتحسن الأداء.
- *EN:* The same movement fault keeps recurring. Reduce difficulty/load or use an easier alternative until form improves.

### `weight_loss_too_fast` — أولوية 70 — ثقة أساسية 0.75

- **الشرط:** (`weight_rate_pct_week` < -1.0) **و** (`weight_entries_21d` >= 4)
- **الإجراء:** `increase_calories_small`
- **الأدلة المعروضة:** `weight_rate_pct_week`, `avg_kcal_vs_target_pct_14d`
- **النص:** معدل نزول الوزن أسرع من 1% أسبوعياً، مما قد يزيد فقدان الكتلة العضلية. يُقترح رفع السعرات 100–200 سعرة يومياً.
- *EN:* Weight is dropping faster than 1%/week, which may increase muscle loss. Consider adding 100–200 kcal/day.

### `ramadan_weight_drop_fast` — أولوية 70 — ثقة أساسية 0.7

- **الشرط:** (`ramadan_active` == true) **و** (`weight_rate_pct_week` < -1.2)
- **الإجراء:** `increase_intake`
- **الأدلة المعروضة:** `weight_rate_pct_week`, `weight_entries_21d`
- **النص:** وزنك ينخفض بسرعة في رمضان (أكثر من 1.2% أسبوعياً). جزء منه سوائل، لكن تأكد من وجبة سحور كاملة ولا تهمل البروتين.
- *EN:* Your weight is dropping fast in Ramadan (>1.2%/week). Part is fluid, but make sure suhoor is complete and protein is not neglected.

### `performance_drop` — أولوية 65 — ثقة أساسية 0.7

- **الشرط:** `e1rm_trend_pct_week` < -1.0
- **الإجراء:** `review_load_recovery`
- **الأدلة المعروضة:** `e1rm_trend_pct_week`, `avg_sleep_h_7d`, `fatigue_avg_3d`, `avg_protein_vs_target_pct_14d`
- **النص:** انخفض مؤشر القوة المقدّر. راجع الحمل التدريبي والنوم والبروتين والاستشفاء قبل زيادة الأحمال.
- *EN:* Estimated strength is trending down. Review training load, sleep, protein and recovery before adding load.

### `weight_plateau` — أولوية 60 — ثقة أساسية 0.7

- **الشرط:** (`goal` in ["loseWeight", "burnFat"]) **و** (`weight_entries_21d` >= 4) **و** (`weight_change_pct_21d` > -0.5)
- **الإجراء:** `review_intake_activity`
- **الأدلة المعروضة:** `weight_change_pct_21d`, `adherence_pct_14d`, `avg_kcal_vs_target_pct_14d`, `meal_log_days_14d`, `avg_steps_7d`
- **النص:** لم ينخفض الوزن بشكل واضح خلال 3 أسابيع. راجع دقة تسجيل الوجبات والالتزام بالسعرات والنشاط اليومي، مع مراعاة أن تغيرات السوائل قد تخفي النزول مؤقتاً.
- *EN:* No clear weight drop in 3 weeks. Review meal-logging accuracy, calorie adherence and daily activity; water shifts can mask loss temporarily.

### `ramadan_short_sleep` — أولوية 60 — ثقة أساسية 0.7

- **الشرط:** (`ramadan_active` == true) **و** (`avg_sleep_h_7d` < 6)
- **الإجراء:** `reorganize_plan`
- **الأدلة المعروضة:** `avg_sleep_h_7d`
- **النص:** نومك في رمضان أقل من 6 ساعات. اختر فترة التدريب بعد الإفطار بدل ما بعد التراويح، وخذ قيلولة قصيرة (20–30 دقيقة) إن أمكن.
- *EN:* Your Ramadan sleep is under 6 h. Prefer the post-iftar window over post-taraweeh and take a 20–30 min nap if possible.

### `gain_stalled` — أولوية 55 — ثقة أساسية 0.65

- **الشرط:** (`goal` in ["buildMuscle", "gainMass"]) **و** (`weight_entries_21d` >= 4) **و** (`weight_rate_pct_week` < 0.1)
- **الإجراء:** `increase_calories_small`
- **الأدلة المعروضة:** `weight_rate_pct_week`, `avg_kcal_vs_target_pct_14d`
- **النص:** الوزن لا يرتفع رغم هدف بناء العضلات. يُقترح زيادة 150–250 سعرة يومياً مع متابعة القوة.
- *EN:* Weight is not increasing despite a muscle-gain goal. Consider +150–250 kcal/day while tracking strength.

### `low_adherence` — أولوية 50 — ثقة أساسية 0.8

- **الشرط:** (`sessions_planned_14d` >= 4) **و** (`adherence_pct_14d` < 60)
- **الإجراء:** `reorganize_plan`
- **الأدلة المعروضة:** `adherence_pct_14d`, `sessions_planned_14d`
- **النص:** نسبة الالتزام أقل من 60%. يُقترح تقليل عدد الأيام أو مدة الجلسة لتناسب ظروفك.
- *EN:* Adherence is below 60%. Consider fewer days or shorter sessions to fit your schedule.

### `low_sleep` — أولوية 45 — ثقة أساسية 0.7

- **الشرط:** `avg_sleep_h_7d` < 6
- **الإجراء:** `improve_sleep`
- **الأدلة المعروضة:** `avg_sleep_h_7d`
- **النص:** متوسط النوم أقل من 6 ساعات. قلة النوم تؤثر على الاستشفاء والأداء؛ حاول الوصول إلى 7–9 ساعات.
- *EN:* Average sleep is under 6 h, which impairs recovery and performance; aim for 7–9 h.

### `progress_ready` — أولوية 40 — ثقة أساسية 0.75

- **الشرط:** (`top_set_success` == true) **و** (`fatigue_avg_3d` < 6) **و** (**ليس** (`pain_max_7d` >= 4))
- **الإجراء:** `increase_load`
- **الأدلة المعروضة:** `top_set_success`, `fatigue_avg_3d`
- **النص:** أكملت أعلى عدد تكرارات مستهدف في جميع المجموعات. يُقترح زيادة الحمل 2.5–5% (أو تكرارين لتمارين وزن الجسم).
- *EN:* You hit the top of the rep range on all sets. Increase load 2.5–5% (or +2 reps for bodyweight work).

### `push_pull_imbalance` — أولوية 35 — ثقة أساسية 0.7

- **الشرط:** (`push_pull_ratio` > 1.5) **أو** (`push_pull_ratio` < 0.67)
- **الإجراء:** `rebalance_program`
- **الأدلة المعروضة:** `push_pull_ratio`
- **النص:** يوجد عدم توازن بين مجموعات الدفع والسحب. يُقترح تعديل التوزيع ليقترب من 1:1.
- *EN:* Push vs pull volume is unbalanced; aim closer to 1:1.

### `missing_equipment` — أولوية 30 — ثقة أساسية 0.9

- **الشرط:** `missing_equipment_count` > 0
- **الإجراء:** `suggest_alternatives`
- **الأدلة المعروضة:** `missing_equipment_count`
- **النص:** بعض تمارين الخطة تحتاج معدات غير متوفرة لديك. تم اقتراح بدائل مناسبة.
- *EN:* Some planned exercises need equipment you don't have; alternatives were suggested.

### `low_protein` — أولوية 25 — ثقة أساسية 0.7

- **الشرط:** (`meal_log_days_14d` >= 5) **و** (`avg_protein_vs_target_pct_14d` < 80)
- **الإجراء:** `increase_protein`
- **الأدلة المعروضة:** `avg_protein_vs_target_pct_14d`
- **النص:** البروتين المسجل أقل من 80% من الاحتياج المقدر. أضف مصدر بروتين لكل وجبة.
- *EN:* Logged protein is under 80% of target; add a protein source to each meal.

### `under_logging` — أولوية 20 — ثقة أساسية 0.6

- **الشرط:** `meal_log_days_14d` < 5
- **الإجراء:** `log_meals`
- **الأدلة المعروضة:** `meal_log_days_14d`
- **النص:** تسجيل الوجبات قليل، لذا فإن توصيات التغذية منخفضة الثقة. سجّل وجباتك لعدة أيام لتحسين الدقة.
- *EN:* Few meals logged, so nutrition advice has low confidence. Log meals for several days.

## معايير تحليل الكاميرا (pose_rules.json)

| التمرين | النوع | المفاصل | البداية → الهدف | أقل مدة تكرار | الأخطاء (الخطورة) |
|---|---|---|---|---|---|
| `squat` | reps | hip-knee-ankle | 160° → 100° (decrease) | 1.2 | knee_valgus (major), trunk_lean (minor), asymmetry (minor) |
| `lunge` | reps | hip-knee-ankle | 160° → 105° (decrease) | 1.2 | trunk_lean (minor) |
| `push_up` | reps | shoulder-elbow-wrist | 155° → 100° (decrease) | 1.0 | hip_sag (major), hip_pike (minor) |
| `bicep_curl` | reps | shoulder-elbow-wrist | 150° → 65° (decrease) | 1.2 | elbow_drift (minor), trunk_lean (minor) |
| `shoulder_press` | reps | shoulder-elbow-wrist | 100° → 155° (increase) | 1.0 | trunk_lean (minor), shoulder_tilt (minor), asymmetry (minor) |
| `lateral_raise` | reps | hip-shoulder-elbow | 30° → 75° (increase) | 1.2 | shoulder_tilt (minor), trunk_lean (minor) |
| `glute_bridge` | reps | shoulder-hip-knee | 140° → 165° (increase) | 1.0 | — |
| `sit_to_stand` | reps | hip-knee-ankle | 115° → 160° (increase) | 0.8 | — |
| `plank` | hold | shoulder-hip-ankle | ثبات [155, 180] | — | hip_sag (major), hip_pike (minor) |
| `wall_sit` | hold | hip-knee-ankle | ثبات [75, 115] | — | — |

**major** = يوقف العد حتى يضغط المستخدم «استكمال بعد التصحيح» ثم يتحقق النظام من وضع البداية. **minor** = تنبيه فقط.
الخطأ يجب أن يستمر 3 إطارات متتالية لتجنب الإنذارات الكاذبة. عند غياب المفاصل 8 إطارات يتوقف التحليل.
