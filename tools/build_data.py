"""Builds assets/data/{muscles,exercises,pose_rules,tests}.json and validates
cross-references (exercise ↔ muscle ↔ alternative ↔ camera rule).
Run: python3 tools/build_data.py
"""
import json, os, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets", "data")

# ----------------------------------------------------------------- muscles
M = lambda id, ar, en, loc_ar, loc_en, fn_ar, fn_en, mv_ar, assist, err_ar, prec_ar, front, back: dict(
    id=id, name_ar=ar, name_en=en, location_ar=loc_ar, location_en=loc_en,
    function_ar=fn_ar, function_en=fn_en, movements_ar=mv_ar, assisting=assist,
    common_errors_ar=err_ar, precautions_ar=prec_ar, view_front=front, view_back=back)

muscles = [
 M("neck","عضلات الرقبة","Neck muscles (SCM, upper trapezius, deep neck flexors)",
   "مقدمة وجانبي وخلف العنق","Front, sides and back of the neck",
   "تثبيت الرأس وتحريكه في الانثناء والبسط والدوران والميل","Stabilise and move the head (flexion, extension, rotation, side-bend)",
   ["انثناء الرقبة","بسط الرقبة","الدوران","الميل الجانبي"],["upper_back","shoulders"],
   ["دفع الرأس للأمام أثناء التمارين","رفع الكتفين نحو الأذنين"],
   ["تجنب الحركات السريعة أو الأحمال على الرأس","أوقف التمرين عند الدوار أو التنميل في الذراع"],True,True),
 M("shoulders","عضلات الكتف (الدالية والكفة المدورة)","Shoulders (deltoids, rotator cuff)",
   "أعلى الذراع حول مفصل الكتف","Top of the arm around the shoulder joint",
   "رفع الذراع للأمام والجانب والخلف وتثبيت مفصل الكتف","Raise the arm forward/sideways/backward and stabilise the joint",
   ["الثني","التبعيد","البسط","الدوران الداخلي والخارجي"],["chest","triceps","upper_back"],
   ["رفع الكتف نحو الأذن","تقويس أسفل الظهر عند الضغط فوق الرأس"],
   ["تجنب الضغط فوق الرأس مع ألم الانحشار","ابدأ بأحمال خفيفة بعد إصابات الكفة المدورة"],True,True),
 M("chest","عضلات الصدر","Chest (pectoralis major/minor)",
   "مقدمة القفص الصدري","Front of the rib cage",
   "تقريب الذراع ودفعها للأمام وتدويرها للداخل","Adduct, push forward and internally rotate the arm",
   ["الدفع الأفقي","تقريب الذراع"],["triceps","shoulders"],
   ["نزول غير كامل","فتح المرفقين 90° عن الجسم"],
   ["تجنب المدى الحركي المؤلم للكتف"],True,False),
 M("biceps","العضلة ذات الرأسين","Biceps brachii",
   "مقدمة العضد","Front of the upper arm",
   "ثني المرفق وتدوير الساعد للخارج","Elbow flexion and forearm supination",
   ["ثني المرفق","السحب"],["forearms","shoulders"],
   ["أرجحة الجذع","تحريك المرفق للأمام"],["تجنب الأحمال الثقيلة مع ألم وتر العضلة"],True,False),
 M("triceps","العضلة ثلاثية الرؤوس","Triceps brachii",
   "خلف العضد","Back of the upper arm",
   "بسط المرفق والمساعدة في بسط الكتف","Elbow extension; assists shoulder extension",
   ["بسط المرفق","الدفع"],["chest","shoulders"],
   ["فتح المرفقين للخارج","قفل المرفق بعنف"],["تجنب الألم في المرفق"],False,True),
 M("forearms","عضلات الساعد","Forearm flexors/extensors",
   "بين المرفق والرسغ","Between elbow and wrist",
   "ثني وبسط الرسغ والأصابع وقوة القبضة","Wrist and finger flexion/extension, grip",
   ["القبض","ثني الرسغ","بسط الرسغ"],["hands","biceps"],
   ["ثني الرسغ أثناء الحمل"],["خفف الحمل عند ألم المرفق الجانبي"],True,True),
 M("hands","عضلات اليد","Intrinsic hand muscles",
   "راحة اليد والأصابع","Palm and fingers",
   "الحركات الدقيقة للأصابع والقبضة الدقيقة","Fine finger movements, precision grip",
   ["القبضة الدقيقة","تبعيد وتقريب الأصابع"],["forearms"],
   ["الضغط بقوة زائدة مع الألم"],["مراعاة التهاب المفاصل والأعصاب الطرفية"],True,False),
 M("abs","عضلات البطن","Abdominals (rectus abdominis, transversus)",
   "مقدمة البطن","Front of the abdomen",
   "ثني الجذع وتثبيت العمود الفقري وزيادة الضغط داخل البطن","Trunk flexion, spinal stabilisation, intra-abdominal pressure",
   ["ثني الجذع","التثبيت"],["obliques","pelvis"],
   ["شد الرقبة باليدين","حبس النفس"],["تجنب حبس النفس مع ارتفاع الضغط","تعديل التمارين أثناء الحمل وبعد الولادة"],True,False),
 M("obliques","العضلات المائلة","Obliques (internal/external)",
   "جانبي البطن","Sides of the abdomen",
   "دوران الجذع وميله ومقاومة الدوران","Trunk rotation, side-bend, anti-rotation",
   ["الدوران","الميل الجانبي"],["abs","lower_back"],
   ["الدوران السريع بالزخم"],["تجنب الدوران مع الحمل عند آلام أسفل الظهر الحادة"],True,True),
 M("upper_back","عضلات الظهر (العريضة والمعينية وشبه المنحرفة)","Upper back (lats, rhomboids, trapezius)",
   "أعلى ووسط الظهر","Upper and middle back",
   "سحب الذراعين وتقريب لوحي الكتف وتثبيتهما","Pull the arms, retract and stabilise the shoulder blades",
   ["السحب الأفقي","السحب العمودي","تقريب لوحي الكتف"],["biceps","shoulders","forearms"],
   ["رفع الكتفين","أرجحة الجسم"],["تجنب السحب فوق الرأس مع ألم الكتف"],False,True),
 M("lower_back","العضلات القطنية (الناصبة للفقار)","Lower back (erector spinae, multifidus)",
   "على جانبي أسفل العمود الفقري","Either side of the lumbar spine",
   "بسط الجذع وتثبيت العمود الفقري","Trunk extension and spinal stabilisation",
   ["بسط الجذع","الثبات"],["glutes","hamstrings"],
   ["تقويس الظهر المفرط","تدوير الظهر تحت الحمل"],["أوقف التمرين مع ألم ممتد إلى الساق أو تنميل"],False,True),
 M("pelvis","عضلات الحوض (قاع الحوض وثانيات الورك)","Pelvic muscles (pelvic floor, hip flexors)",
   "داخل الحوض ومقدمة الورك","Inside the pelvis and front of the hip",
   "دعم أعضاء الحوض وثني الورك وتثبيت الحوض","Support pelvic organs, hip flexion, pelvic stability",
   ["ثني الورك","تثبيت الحوض"],["abs","quads"],
   ["ميل الحوض الزائد للأمام"],["تعديل التمارين بعد الولادة أو جراحة الحوض بإشراف المختص"],True,False),
 M("glutes","العضلات الألوية","Glutes (maximus, medius, minimus)",
   "الأرداف","Buttocks",
   "بسط الورك وتبعيده وتثبيت الحوض أثناء المشي","Hip extension, abduction, pelvic stability in gait",
   ["بسط الورك","التبعيد","الدوران الخارجي"],["hamstrings","lower_back","abductors"],
   ["الاعتماد على أسفل الظهر بدلاً من الورك"],["تجنب المدى المؤلم بعد إصابات الورك"],False,True),
 M("quads","عضلات الفخذ الأمامية","Quadriceps",
   "مقدمة الفخذ","Front of the thigh",
   "بسط الركبة والمساعدة في ثني الورك","Knee extension; rectus femoris assists hip flexion",
   ["بسط الركبة","القرفصاء","الصعود"],["glutes","adductors"],
   ["انهيار الركبة للداخل","رفع الكعبين"],["خفف العمق مع ألم الركبة الأمامي"],True,False),
 M("hamstrings","عضلات الفخذ الخلفية","Hamstrings",
   "خلف الفخذ","Back of the thigh",
   "ثني الركبة وبسط الورك","Knee flexion and hip extension",
   ["ثني الركبة","بسط الورك","الانحناء من الورك"],["glutes","calves"],
   ["تدوير الظهر في تمارين الانحناء"],["تجنب الإطالة القوية بعد الشد العضلي الحاد"],False,True),
 M("adductors","العضلات المقربة","Hip adductors",
   "الجهة الداخلية للفخذ","Inner thigh",
   "تقريب الفخذ وتثبيت الحوض","Hip adduction, pelvic stability",
   ["تقريب الورك"],["quads","pelvis"],
   ["التباعد الزائد في الإطالة"],["تجنب الألم في الأربية"],True,False),
 M("abductors","العضلات المبعدة","Hip abductors (glute med/min, TFL)",
   "جانب الورك","Side of the hip",
   "تبعيد الفخذ ومنع هبوط الحوض أثناء الوقوف على رجل واحدة","Hip abduction; prevent pelvic drop on one leg",
   ["تبعيد الورك","الوقوف على رجل"],["glutes"],
   ["ميل الجذع للتعويض"],["ابدأ بدون مقاومة بعد جراحة الورك"],True,True),
 M("calves","عضلات الساق","Calves (gastrocnemius, soleus)",
   "خلف أسفل الساق","Back of the lower leg",
   "ثني القدم للأسفل والمساعدة في ثني الركبة","Ankle plantarflexion; assists knee flexion",
   ["رفع الكعب","الدفع أثناء المشي والجري"],["feet","hamstrings"],
   ["الحركة السريعة دون تحكم"],["تجنب القفز مع إصابة وتر أخيل"],False,True),
 M("feet","عضلات القدم","Foot muscles (intrinsics, tibialis anterior)",
   "باطن القدم ومقدمة الساق","Sole of the foot and front of the shin",
   "دعم قوس القدم والتوازن ورفع مقدمة القدم","Arch support, balance, ankle dorsiflexion",
   ["ثني القدم للأعلى","قبض أصابع القدم","التوازن"],["calves"],
   ["انهيار قوس القدم"],["مراعاة اعتلال الأعصاب لدى مرضى السكري"],True,True),
]
MIDS = {m["id"] for m in muscles}

# ----------------------------------------------------------------- exercises
def E(id, ar, en, cat, prim, sec, lvl, equip, env, steps_ar, steps_en, errors_ar, prec_ar,
      contra, alts, camera=None, met=3.5, pattern=None, ref_angles=None, phases_ar=None,
      tempo="2-0-2", hold=False):
    return dict(id=id, name_ar=ar, name_en=en, category=cat, primary=prim, secondary=sec,
        level=lvl, equipment=equip, environments=env, steps_ar=steps_ar, steps_en=steps_en,
        phases_ar=phases_ar or ["وضع البداية","المرحلة اللامركزية (النزول)","المرحلة المركزية (الصعود)"],
        ref_angles=ref_angles, common_errors_ar=errors_ar, precautions_ar=prec_ar,
        contraindications=contra, alternatives=alts, camera_rule=camera, met=met,
        pattern=pattern, tempo=tempo, hold=hold, media=None,
        references=["ACSM's Guidelines for Exercise Testing and Prescription, 11th ed. (2021)"])

ALL = ["home","gym","outdoor","work","small_space","limited"]
HOME = ["home","outdoor","work","small_space","limited"]

exercises = [
 # --- lower body
 E("squat_bw","القرفصاء بوزن الجسم","Bodyweight squat","strength",["quads","glutes"],["hamstrings","adductors","abs"],1,["none"],ALL,
   ["قف والقدمان بعرض الكتفين","ادفع الورك للخلف واثنِ الركبتين","انزل حتى يصبح الفخذ قريباً من الموازاة","ادفع بالكعبين للصعود"],
   ["Stand feet shoulder-width","Push hips back and bend knees","Lower until thighs near parallel","Drive through heels to stand"],
   ["انهيار الركبتين للداخل","رفع الكعبين","ميل الجذع الزائد"],["خفف العمق مع ألم الركبة"],["knee_injury_acute"],["chair_squat","wall_sit"],
   camera="squat",met=5.0,pattern="squat",ref_angles={"knee_bottom":"90-100°","knee_top":">160°"}),
 E("chair_squat","القرفصاء إلى الكرسي","Box/chair squat","strength",["quads","glutes"],["hamstrings"],1,["chair"],HOME+["gym"],
   ["قف أمام كرسي ثابت","انزل ببطء حتى تلمس المقعد","انهض دون استخدام اليدين إن أمكن"],
   ["Stand in front of a stable chair","Lower slowly to touch the seat","Stand up without hands if possible"],
   ["السقوط على الكرسي","انهيار الركبتين"],["استخدم كرسياً ثابتاً غير متحرك ومستنداً إلى الحائط"],[],["squat_bw","sit_to_stand"],camera="squat",met=3.5,pattern="squat"),
 E("sit_to_stand","الجلوس والوقوف","Sit-to-stand","functional",["quads","glutes"],["abs"],1,["chair"],HOME+["gym"],
   ["اجلس في منتصف كرسي ثابت والذراعان متقاطعتان على الصدر","قف بالكامل ثم اجلس"],
   ["Sit mid-chair, arms crossed","Stand fully, then sit back down"],
   ["عدم الوقوف الكامل","الاندفاع بالجذع"],["ضع الكرسي مستنداً إلى الحائط","توقف عند الدوار"],[],["chair_squat"],camera="sit_to_stand",met=3.0,pattern="squat",
   phases_ar=["الجلوس","الوقوف","العودة للجلوس"]),
 E("goblet_squat","قرفصاء الكأس","Goblet squat","strength",["quads","glutes"],["abs","upper_back"],2,["dumbbell","water_bottles","kettlebell"],ALL,
   ["احمل الوزن أمام الصدر","انزل بظهر مستقيم","اصعد بالدفع من الكعبين"],
   ["Hold weight at chest","Squat with a neutral spine","Drive up through heels"],
   ["انحناء الظهر","انهيار الركبتين"],["تأكد من إحكام قبضة الوزن"],["knee_injury_acute","low_back_pain_acute"],["squat_bw"],camera="squat",met=5.0,pattern="squat"),
 E("lunge","الطعن الأمامي","Forward lunge","strength",["quads","glutes"],["hamstrings","adductors"],2,["none"],ALL,
   ["خطوة للأمام","انزل حتى تقارب الركبة الخلفية الأرض","ادفع بالقدم الأمامية للعودة"],
   ["Step forward","Lower until back knee nears floor","Push back to start"],
   ["ميل الجذع","انهيار الركبة الأمامية للداخل"],["استخدم جداراً للتوازن عند الحاجة"],["knee_injury_acute","balance_impairment"],["split_squat_supported","chair_squat"],camera="lunge",met=4.0,pattern="lunge"),
 E("split_squat_supported","القرفصاء المنقسمة مع سند","Supported split squat","strength",["quads","glutes"],["adductors"],1,["chair","wall"],HOME,
   ["قف بوضعية خطوة مع وضع اليد على كرسي أو جدار","انزل وارتفع في نفس المكان"],
   ["Stagger stance holding a chair/wall","Lower and rise in place"],
   ["نقل الوزن للقدم الخلفية فقط"],["استخدم سنداً ثابتاً"],[],["chair_squat"],camera="lunge",met=3.5,pattern="lunge"),
 E("glute_bridge","جسر الألوية","Glute bridge","strength",["glutes"],["hamstrings","lower_back"],1,["none"],HOME+["gym"],
   ["استلقِ على الظهر والركبتان مثنيتان","ارفع الورك حتى يستقيم الجسم من الكتف للركبة","انزل ببطء"],
   ["Lie on back, knees bent","Lift hips to a straight shoulder–knee line","Lower slowly"],
   ["تقويس أسفل الظهر","الدفع بأصابع القدم"],["تجنب الاستلقاء على الظهر لفترات طويلة في الحمل المتقدم"],["pregnancy_late"],["hip_hinge_bw"],camera="glute_bridge",met=3.0,pattern="hinge"),
 E("hip_hinge_bw","الانحناء من الورك","Hip hinge (bodyweight)","strength",["hamstrings","glutes"],["lower_back"],1,["none"],ALL,
   ["قف والركبتان مثنيتان قليلاً","ادفع الورك للخلف مع ظهر مستقيم","عد للوقوف بشد الألوية"],
   ["Soft knees","Push hips back with a neutral spine","Return by squeezing glutes"],
   ["تدوير الظهر"],["أوقف مع ألم أسفل الظهر الممتد للساق"],["low_back_pain_acute"],["glute_bridge"],met=3.0,pattern="hinge"),
 E("rdl_db","الرفعة الرومانية بالدمبل","Dumbbell Romanian deadlift","strength",["hamstrings","glutes"],["lower_back","forearms"],2,["dumbbell","water_bottles","barbell"],ALL,
   ["احمل الأوزان أمام الفخذين","انحنِ من الورك مع ظهر مستقيم","انزل حتى منتصف الساق ثم اصعد"],
   ["Hold weights at thighs","Hinge at hips, neutral spine","Lower to mid-shin and return"],
   ["تدوير الظهر","ثني الركبتين كثيراً"],["ابدأ بأوزان خفيفة"],["low_back_pain_acute"],["hip_hinge_bw","glute_bridge"],met=5.0,pattern="hinge"),
 E("calf_raise","رفع الكعبين","Calf raise","strength",["calves"],["feet"],1,["none","wall"],ALL,
   ["قف مستنداً إلى جدار","ارفع الكعبين لأعلى نقطة","انزل ببطء"],["Stand by a wall","Rise onto toes","Lower slowly"],
   ["الارتداد السريع"],["تجنب مع إصابة وتر أخيل الحادة"],["achilles_injury"],["seated_calf_raise"],met=2.8,pattern="calf"),
 E("seated_calf_raise","رفع الكعبين جالساً","Seated calf raise","strength",["calves"],["feet"],1,["chair"],HOME,
   ["اجلس والقدمان على الأرض","ارفع الكعبين ثم أنزلهما"],["Sit, feet flat","Raise and lower heels"],[],[],[],["calf_raise"],met=2.0,pattern="calf"),
 E("wall_sit","الجلوس على الحائط","Wall sit","strength",["quads"],["glutes"],2,["wall"],HOME,
   ["اسند ظهرك إلى الحائط","انزل حتى تقارب الركبتان 90°","اثبت للمدة المحددة"],["Back against wall","Slide to ~90° knees","Hold"],
   ["نزول الركبتين أمام الأصابع كثيراً"],["تجنب حبس النفس"],["knee_injury_acute","hypertension_uncontrolled"],["chair_squat"],camera="wall_sit",met=3.0,pattern="squat",hold=True,
   phases_ar=["النزول","الثبات","الصعود"]),
 E("side_lying_abduction","تبعيد الورك جانبياً","Side-lying hip abduction","strength",["abductors"],["glutes"],1,["none"],HOME,
   ["استلقِ على جانبك","ارفع الرجل العليا دون تدوير الحوض","انزل ببطء"],["Lie on side","Lift top leg without rolling pelvis","Lower slowly"],
   ["تدوير الحوض للخلف"],[],[],["band_lateral_walk"],met=2.5,pattern="abduction"),
 E("band_lateral_walk","المشي الجانبي بالمطاط","Band lateral walk","strength",["abductors","glutes"],["quads"],2,["band"],HOME+["gym"],
   ["ضع المطاط فوق الركبتين","انحنِ قليلاً وامشِ جانبياً"],["Band above knees","Half-squat and step sideways"],
   ["انهيار الركبتين للداخل"],["تأكد من سلامة المطاط من التشقق"],[],["side_lying_abduction"],met=3.0,pattern="abduction"),
 E("adductor_squeeze","ضغط المقربات بالوسادة","Adductor squeeze","strength",["adductors"],["pelvis"],1,["none"],HOME,
   ["استلقِ أو اجلس ووسادة بين الركبتين","اضغط 5 ثوانٍ ثم استرخِ"],["Pillow between knees","Squeeze 5 s, relax"],[],["تجنب مع ألم الأربية الحاد"],["groin_injury"],[],met=2.0,pattern="adduction"),
 # --- upper push
 E("push_up","الضغط","Push-up","strength",["chest","triceps"],["shoulders","abs"],2,["none"],ALL,
   ["ضع اليدين أوسع قليلاً من الكتفين","حافظ على استقامة الجسم","انزل حتى يقارب الصدر الأرض ثم ادفع"],
   ["Hands slightly wider than shoulders","Body in a straight line","Lower chest near floor, push up"],
   ["هبوط الورك","رفع الورك","فتح المرفقين 90°"],["خفف الشدة مع ألم الرسغ أو الكتف"],["wrist_injury","shoulder_injury_acute"],["incline_push_up","wall_push_up"],camera="push_up",met=3.8,pattern="push_h"),
 E("incline_push_up","الضغط المائل","Incline push-up","strength",["chest","triceps"],["shoulders"],1,["chair","wall","bench"],HOME+["gym"],
   ["ضع اليدين على سطح ثابت مرتفع","انزل بجسم مستقيم ثم ادفع"],["Hands on a stable raised surface","Lower with a straight body, push"],
   ["هبوط الورك"],["تأكد أن السطح ثابت ولا ينزلق"],["wrist_injury"],["wall_push_up","push_up"],camera="push_up",met=3.0,pattern="push_h"),
 E("wall_push_up","الضغط على الحائط","Wall push-up","strength",["chest","triceps"],["shoulders"],1,["wall"],HOME,
   ["قف مقابل الحائط","اثنِ المرفقين لتقريب الصدر ثم ادفع"],["Face a wall","Bend elbows, then push away"],[],[],[],["incline_push_up"],met=2.5,pattern="push_h"),
 E("db_bench_press","ضغط الصدر بالدمبل","Dumbbell bench press","strength",["chest","triceps"],["shoulders"],2,["dumbbell","bench"],["gym","home"],
   ["استلقِ على المقعد","انزل الأوزان بجانب الصدر","ادفع للأعلى"],["Lie on bench","Lower weights beside chest","Press up"],
   ["تقويس الظهر الزائد"],["استخدم مساعداً للأوزان الثقيلة"],["shoulder_injury_acute"],["push_up"],met=5.0,pattern="push_h"),
 E("shoulder_press","الضغط فوق الرأس","Overhead press","strength",["shoulders","triceps"],["upper_back","abs"],2,["dumbbell","water_bottles","band"],ALL,
   ["احمل الأوزان عند مستوى الكتف","ادفع للأعلى دون تقويس الظهر","انزل ببطء"],["Weights at shoulder level","Press overhead without arching","Lower slowly"],
   ["تقويس أسفل الظهر","عدم تساوي الذراعين"],["تجنب مع ألم انحشار الكتف"],["shoulder_impingement","hypertension_uncontrolled"],["lateral_raise","pike_push_up"],camera="shoulder_press",met=4.0,pattern="push_v"),
 E("pike_push_up","ضغط الكتف المائل","Pike push-up","strength",["shoulders","triceps"],["chest"],3,["none"],ALL,
   ["اتخذ وضع V المقلوب","اثنِ المرفقين لتقريب الرأس من الأرض ثم ادفع"],["Inverted-V position","Bend elbows head toward floor, press"],
   ["سقوط الرأس بسرعة"],["غير مناسب مع ارتفاع الضغط أو الجلوكوما"],["hypertension_uncontrolled","glaucoma","shoulder_injury_acute"],["shoulder_press"],met=4.0,pattern="push_v"),
 E("lateral_raise","الرفرفة الجانبية","Lateral raise","strength",["shoulders"],["upper_back"],1,["dumbbell","water_bottles","band"],ALL,
   ["قف والأوزان بجانبك","ارفع الذراعين جانباً حتى مستوى الكتف","انزل ببطء"],["Weights at sides","Raise to shoulder height","Lower slowly"],
   ["رفع الكتفين","أرجحة الجسم"],["لا ترفع فوق مستوى الكتف مع الألم"],["shoulder_impingement"],["band_pull_apart"],camera="lateral_raise",met=3.0,pattern="raise"),
 E("triceps_dip_chair","الغطس على الكرسي","Chair dip","strength",["triceps"],["chest","shoulders"],2,["chair"],HOME,
   ["اجلس على حافة كرسي ثابت","انزل بثني المرفقين ثم ادفع"],["Sit on edge of stable chair","Lower by bending elbows, push up"],
   ["النزول العميق المؤلم للكتف"],["كرسي ثابت مستند إلى الحائط فقط"],["shoulder_injury_acute","wrist_injury"],["triceps_extension_band"],met=3.5,pattern="push_v"),
 E("triceps_extension_band","بسط الثلاثية بالمطاط","Band triceps extension","strength",["triceps"],[],1,["band","dumbbell","water_bottles"],ALL,
   ["ثبت المرفقين بجانب الجسم","ابسط المرفقين بالكامل ثم عد ببطء"],["Elbows fixed by sides","Extend fully, return slowly"],["تحريك المرفقين"],[],[],["triceps_dip_chair"],met=2.8,pattern="arm"),
 # --- upper pull
 E("db_row","التجديف بالدمبل","One-arm dumbbell row","strength",["upper_back"],["biceps","forearms"],2,["dumbbell","water_bottles"],ALL,
   ["اسند يداً وركبة على مقعد/كرسي","اسحب الوزن نحو الورك","انزل ببطء"],["Support hand & knee on bench/chair","Row weight to hip","Lower slowly"],
   ["تدوير الجذع","رفع الكتف"],["حافظ على ظهر مستقيم"],["low_back_pain_acute"],["band_row","towel_row"],met=4.0,pattern="pull_h"),
 E("band_row","التجديف بالمطاط","Band row","strength",["upper_back"],["biceps"],1,["band"],ALL,
   ["ثبت المطاط بنقطة آمنة","اسحب نحو البطن مع تقريب لوحي الكتف"],["Anchor band securely","Pull to belly, squeeze shoulder blades"],
   ["رفع الكتفين"],["تأكد من تثبيت المطاط جيداً لتجنب ارتداده"],[],["db_row","towel_row"],met=3.5,pattern="pull_h"),
 E("towel_row","التجديف بالمنشفة والباب","Door/towel isometric row","strength",["upper_back"],["biceps","forearms"],1,["none"],HOME,
   ["لف منشفة حول عمود ثابت","اسحب بقوة لمدة 5–10 ثوانٍ"],["Loop towel round a fixed post","Pull hard 5–10 s"],[],["لا تستخدم مقبض الباب"],[],["band_row"],met=2.5,pattern="pull_h"),
 E("lat_pulldown","السحب العلوي","Lat pulldown","strength",["upper_back"],["biceps"],2,["machine"],["gym"],
   ["اجلس وثبت الفخذين","اسحب البار نحو أعلى الصدر","عد ببطء"],["Sit, thighs secured","Pull bar to upper chest","Return slowly"],
   ["السحب خلف الرقبة","أرجحة الجسم"],[],["shoulder_injury_acute"],["band_pulldown"],met=4.0,pattern="pull_v"),
 E("band_pulldown","السحب العلوي بالمطاط","Band pulldown","strength",["upper_back"],["biceps"],1,["band"],HOME+["gym"],
   ["ثبت المطاط عالياً","اسحب نحو الصدر مع خفض الكتفين"],["Anchor band high","Pull to chest, shoulders down"],[],["تثبيت آمن للمطاط"],[],["lat_pulldown"],met=3.5,pattern="pull_v"),
 E("pull_up","العقلة","Pull-up","strength",["upper_back","biceps"],["forearms","abs"],3,["pullup_bar"],["gym","outdoor","home"],
   ["امسك البار","اسحب حتى يتجاوز الذقن البار","انزل ببطء"],["Grip the bar","Pull chin over bar","Lower slowly"],["الأرجحة","المدى الجزئي"],
   ["تأكد من تحمل البار للوزن"],["shoulder_injury_acute"],["lat_pulldown","band_pulldown"],met=8.0,pattern="pull_v"),
 E("bicep_curl","ثني المرفقين","Biceps curl","strength",["biceps"],["forearms"],1,["dumbbell","water_bottles","band"],ALL,
   ["قف والأوزان بجانبك","اثنِ المرفقين دون تحريكهما للأمام","انزل ببطء"],["Weights at sides","Curl without moving elbows","Lower slowly"],
   ["أرجحة الجذع","تحريك المرفق"],[],[],["band_row","towel_row"],camera="bicep_curl",met=2.8,pattern="arm"),
 E("band_pull_apart","فتح المطاط","Band pull-apart","strength",["upper_back","shoulders"],[],1,["band"],ALL,
   ["امسك المطاط أمامك","افتح الذراعين حتى يلمس المطاط الصدر"],["Hold band in front","Pull apart to chest"],["رفع الكتفين"],[],[],["lateral_raise"],met=2.5,pattern="pull_h"),
 E("farmer_carry","حمل المزارع","Farmer carry","functional",["forearms","upper_back"],["abs","obliques"],2,["dumbbell","water_bottles","kettlebell"],ALL,
   ["احمل وزنين متساويين","امشِ بجسم مستقيم"],["Hold two equal weights","Walk tall"],["ميل الجذع"],["أوزان منزلية مغلقة بإحكام فقط"],[],["suitcase_hold"],met=4.0,pattern="carry"),
 E("grip_squeeze","تقوية القبضة","Grip squeeze","rehab",["forearms","hands"],[],1,["none","ball"],ALL,
   ["اضغط على كرة إسفنجية أو منشفة ملفوفة","اثبت 3–5 ثوانٍ ثم استرخِ"],["Squeeze a soft ball/rolled towel","Hold 3–5 s, relax"],[],["توقف مع التنميل"],[],["finger_opposition"],met=1.5,pattern="grip"),
 E("finger_opposition","تقابل الأصابع","Finger opposition","rehab",["hands"],["forearms"],1,["none"],ALL,
   ["المس طرف الإبهام بكل إصبع بالترتيب","كرر ببطء ودقة"],["Touch thumb tip to each fingertip in turn","Repeat slowly and precisely"],[],[],[],["grip_squeeze"],met=1.3,pattern="fine_motor"),
 # --- core
 E("plank","البلانك","Plank","strength",["abs"],["obliques","shoulders","glutes"],2,["none"],ALL,
   ["استند على الساعدين وأصابع القدمين","حافظ على خط مستقيم من الكتف للكاحل","تنفس بانتظام"],["Forearms and toes","Straight shoulder-to-ankle line","Breathe steadily"],
   ["هبوط الورك","رفع الورك"],["تجنب حبس النفس مع ارتفاع الضغط"],["hypertension_uncontrolled","shoulder_injury_acute"],["knee_plank","dead_bug"],camera="plank",met=3.0,pattern="core",hold=True,
   phases_ar=["اتخاذ الوضعية","الثبات","الإنهاء"]),
 E("knee_plank","البلانك على الركبتين","Knee plank","strength",["abs"],["shoulders"],1,["none"],ALL,
   ["استند على الساعدين والركبتين","حافظ على خط مستقيم من الكتف للركبة"],["Forearms and knees","Straight shoulder-to-knee line"],["هبوط الورك"],[],[],["plank","dead_bug"],met=2.5,pattern="core",hold=True),
 E("dead_bug","الحشرة الميتة","Dead bug","strength",["abs"],["obliques","pelvis"],1,["none"],HOME,
   ["استلقِ والذراعان والركبتان للأعلى","مد ذراعاً ورجلاً متقابلتين ببطء مع تثبيت أسفل الظهر"],["Lie on back, arms & knees up","Extend opposite arm/leg slowly, low back stays down"],
   ["تقوس أسفل الظهر"],[],["pregnancy_late"],["knee_plank"],met=2.5,pattern="core"),
 E("side_plank","البلانك الجانبي","Side plank","strength",["obliques"],["abductors","shoulders"],2,["none"],ALL,
   ["استند على ساعد واحد وجانب القدم","ارفع الورك لخط مستقيم"],["One forearm, side of foot","Lift hips into line"],["هبوط الورك"],[],["shoulder_injury_acute"],["knee_plank"],met=3.0,pattern="core",hold=True),
 E("bird_dog","الطائر والكلب","Bird dog","strength",["lower_back","glutes"],["abs","shoulders"],1,["none"],HOME,
   ["على اليدين والركبتين","مد ذراعاً ورجلاً متقابلتين دون تدوير الحوض"],["Hands and knees","Extend opposite arm/leg, no pelvic rotation"],["تقويس الظهر"],[],["wrist_injury"],["dead_bug"],met=2.5,pattern="core"),
 E("suitcase_hold","حمل الحقيبة الجانبي","Suitcase hold","functional",["obliques","forearms"],["abs"],1,["dumbbell","water_bottles"],ALL,
   ["احمل وزناً بيد واحدة","قف مستقيماً دون ميل 20–30 ثانية"],["Hold weight in one hand","Stand tall without leaning 20–30 s"],["الميل للجانب"],[],[],["farmer_carry"],met=2.5,pattern="carry",hold=True),
 # --- neck / posture / mobility
 E("chin_tuck","سحب الذقن","Chin tuck","mobility",["neck"],["upper_back"],1,["none"],ALL,
   ["اجلس أو قف مستقيماً","اسحب الذقن للخلف أفقياً دون إمالة الرأس","اثبت 5 ثوانٍ"],["Sit/stand tall","Glide chin straight back","Hold 5 s"],
   ["إمالة الرأس للأسفل"],["توقف مع الدوار أو تنميل الذراع"],["neck_injury_acute"],["wall_angel"],met=1.3,pattern="posture",hold=True),
 E("wall_angel","ملاك الحائط","Wall angel","mobility",["upper_back","shoulders"],["neck"],1,["wall"],HOME,
   ["قف وظهرك للحائط","حرك الذراعين لأعلى وأسفل مع ملامسة الحائط"],["Back to wall","Slide arms up and down touching wall"],["تقويس أسفل الظهر"],[],["shoulder_injury_acute"],["band_pull_apart"],met=2.0,pattern="posture"),
 E("cat_cow","القطة والبقرة","Cat–cow","mobility",["lower_back","abs"],["neck"],1,["none"],HOME,
   ["على اليدين والركبتين","قوّس الظهر للأعلى ثم للأسفل ببطء مع التنفس"],["Hands and knees","Round then arch slowly with breath"],[],[],["wrist_injury"],[],met=2.0,pattern="mobility"),
 E("hip_flexor_stretch","إطالة ثانيات الورك","Hip flexor stretch","stretch",["pelvis","quads"],[],1,["none"],ALL,
   ["ركبة على الأرض والأخرى للأمام","ادفع الورك للأمام بلطف 30 ثانية"],["Half-kneel","Shift hips forward gently 30 s"],["تقويس الظهر"],[],["knee_injury_acute"],[],met=2.0,pattern="stretch",hold=True),
 E("hamstring_stretch","إطالة الفخذ الخلفية","Hamstring stretch","stretch",["hamstrings"],["calves"],1,["none","chair"],ALL,
   ["ضع الكعب على سطح منخفض","انحنِ من الورك بظهر مستقيم 30 ثانية"],["Heel on low surface","Hinge forward, flat back, 30 s"],["تدوير الظهر"],[],[],[],met=2.0,pattern="stretch",hold=True),
 E("quad_stretch","إطالة الفخذ الأمامية","Standing quad stretch","stretch",["quads"],["pelvis"],1,["wall"],ALL,
   ["استند إلى الحائط","امسك القدم واسحبها نحو الألوية 30 ثانية"],["Hold wall","Pull foot to glutes 30 s"],[],["استخدم سنداً للتوازن"],["knee_injury_acute"],[],met=2.0,pattern="stretch",hold=True),
 E("chest_doorway_stretch","إطالة الصدر عند الباب","Doorway chest stretch","stretch",["chest"],["shoulders"],1,["wall"],HOME+["work"],
   ["ضع الساعدين على إطار الباب","تقدم خطوة بلطف 30 ثانية"],["Forearms on door frame","Step through gently 30 s"],[],["لا تتجاوز حد الشد المريح"],["shoulder_injury_acute"],[],met=2.0,pattern="stretch",hold=True),
 E("calf_stretch","إطالة الساق","Wall calf stretch","stretch",["calves"],["feet"],1,["wall"],ALL,
   ["ادفع الحائط والرجل الخلفية مستقيمة","الكعب على الأرض 30 ثانية"],["Push wall, back leg straight","Heel down 30 s"],[],[],[],[],met=2.0,pattern="stretch",hold=True),
 E("child_pose","وضعية الطفل","Child's pose","stretch",["lower_back","upper_back"],["glutes"],1,["none"],HOME,
   ["اجلس على الكعبين","مد الذراعين للأمام وأرخِ الجذع"],["Sit on heels","Reach arms forward, relax"],[],[],["knee_injury_acute"],[],met=1.5,pattern="stretch",hold=True),
 E("ankle_circles","دوائر الكاحل","Ankle circles","mobility",["feet","calves"],[],1,["none"],ALL,
   ["ارفع القدم قليلاً","حرك الكاحل بدوائر في الاتجاهين"],["Lift foot","Circle ankle both ways"],[],[],[],[],met=1.5,pattern="mobility"),
 E("shoulder_rom_flexion","مدى ثني الكتف","Shoulder flexion ROM","rehab",["shoulders"],[],1,["none"],ALL,
   ["قف جانبياً للكاميرا","ارفع الذراع للأمام لأعلى مدى مريح"],["Stand side-on to camera","Raise arm forward to comfortable max"],[],["لا تتجاوز حد الألم"],[],["wall_angel"],met=1.5,pattern="rom"),
 # --- balance / cardio
 E("single_leg_stance","الوقوف على رجل واحدة","Single-leg stance","balance",["abductors","feet"],["glutes","calves"],1,["none","wall"],ALL,
   ["قف بجانب جدار أو كرسي","ارفع قدماً واثبت حتى 30 ثانية"],["Stand by wall/chair","Lift one foot, hold up to 30 s"],["ميل الجذع"],["سند قريب دائماً لكبار السن"],["balance_impairment_severe"],["tandem_stance"],met=1.5,pattern="balance",hold=True),
 E("tandem_stance","الوقوف المترادف","Tandem stance","balance",["feet","abductors"],[],1,["none","wall"],ALL,
   ["ضع قدماً أمام الأخرى على خط واحد","اثبت 30 ثانية بجانب سند"],["Heel-to-toe stance","Hold 30 s near support"],[],["سند قريب"],[],["single_leg_stance"],met=1.5,pattern="balance",hold=True),
 E("heel_toe_walk","المشي كعب–أصابع","Heel-to-toe walk","balance",["feet","calves"],["abs"],1,["none"],ALL,
   ["امشِ بخط مستقيم والكعب يلامس أصابع القدم الأخرى"],["Walk a straight line heel touching toes"],[],["بجانب جدار"],["balance_impairment_severe"],["tandem_stance"],met=2.0,pattern="balance"),
 E("brisk_walk","المشي السريع","Brisk walking","cardio",["quads","calves"],["glutes","hamstrings"],1,["none"],["outdoor","gym","home"],
   ["امشِ بوتيرة تسمح بالكلام دون الغناء"],["Walk at a pace where you can talk but not sing"],[],["حذاء مناسب"],[],["march_in_place"],met=4.3,pattern="cardio",
   phases_ar=["إحماء","وتيرة مستهدفة","تهدئة"]),
 E("march_in_place","المشي في المكان","Marching in place","cardio",["quads","pelvis"],["calves"],1,["none"],ALL,
   ["ارفع الركبتين بالتبادل","حرك الذراعين"],["Alternate knee lifts","Swing arms"],[],[],[],["brisk_walk"],met=3.5,pattern="cardio"),
 E("step_up","الصعود على درجة","Step-up","strength",["quads","glutes"],["calves"],2,["step"],HOME+["gym","outdoor"],
   ["اصعد بقدم كاملة على درجة ثابتة","اصعد بالكامل ثم انزل ببطء"],["Whole foot on a stable step","Step up fully, lower slowly"],["الدفع بالقدم السفلى"],["درجة ثابتة غير منزلقة"],["balance_impairment_severe","knee_injury_acute"],["march_in_place"],met=5.0,pattern="lunge"),
 E("jumping_jacks","القفز المفتوح","Jumping jacks","cardio",["calves","shoulders"],["quads"],2,["none"],ALL,
   ["اقفز مع فتح الرجلين ورفع الذراعين","عد للوضع الأصلي"],["Jump feet out, arms up","Return"],[],["غير مناسب مع آلام الركبة أو الحمل"],["knee_injury_acute","pregnancy","osteoporosis"],["march_in_place"],met=7.7,pattern="cardio"),
 E("burpee","البيربي","Burpee","cardio",["quads","chest"],["abs","shoulders"],3,["none"],ALL,
   ["انزل للقرفصاء","اقفز للخلف لوضع الضغط","عد واقفز لأعلى"],["Squat down","Kick back to plank","Return and jump"],["هبوط الورك"],["للمستخدمين المناسبين صحياً فقط"],["hypertension_uncontrolled","knee_injury_acute","cardiovascular","pregnancy"],["squat_bw","march_in_place"],met=8.0,pattern="cardio"),
 E("cycling","ركوب الدراجة","Cycling","cardio",["quads"],["hamstrings","calves"],1,["bike"],["outdoor","gym"],
   ["اضبط ارتفاع المقعد","حافظ على وتيرة ثابتة"],["Set saddle height","Keep a steady cadence"],[],["خوذة في الخارج"],[],["brisk_walk"],met=6.8,pattern="cardio"),
]
EIDS = {e["id"] for e in exercises}

# Animation keyframes (joint angles in degrees) for camera-supported exercises.
# Rendered by the in-app StickFigure widget as an illustrative animation.
keyframes = {
 "squat": [{"knee":175,"hip":175,"trunk":5},{"knee":95,"hip":85,"trunk":35},{"knee":175,"hip":175,"trunk":5}],
 "push_up": [{"elbow":175,"body":0},{"elbow":90,"body":0},{"elbow":175,"body":0}],
 "bicep_curl": [{"elbow":170},{"elbow":45},{"elbow":170}],
 "shoulder_press": [{"elbow":80,"arm":170},{"elbow":175,"arm":180},{"elbow":80,"arm":170}],
 "lateral_raise": [{"arm":10},{"arm":85},{"arm":10}],
 "lunge": [{"knee":175,"hip":175},{"knee":95,"hip":100},{"knee":175,"hip":175}],
 "glute_bridge": [{"hip":120},{"hip":175},{"hip":120}],
 "sit_to_stand": [{"knee":90,"hip":90},{"knee":175,"hip":175},{"knee":90,"hip":90}],
 "plank": [{"body":0},{"body":0}],
 "wall_sit": [{"knee":95,"hip":95},{"knee":95,"hip":95}],
}
for e in exercises:
    if e["camera_rule"]:
        e["keyframes"] = keyframes.get(e["camera_rule"])

# ----------------------------------------------------------------- camera rules
pose_rules = {
 "version": 1,
 "rules": {
  "squat": {"type":"reps","joints":["hip","knee","ankle"],"direction":"decrease","start":160,"target":100,"min_rep_s":1.2,
            "view":"front_or_side",
            "faults":[{"code":"knee_valgus","severity":"major","params":{"ratio":0.75}},
                      {"code":"trunk_lean","severity":"minor","params":{"max_deg":50}},
                      {"code":"asymmetry","severity":"minor","params":{"joints":["hip","knee","ankle"],"max_deg":20}}]},
  "lunge": {"type":"reps","joints":["hip","knee","ankle"],"direction":"decrease","start":160,"target":105,"min_rep_s":1.2,"view":"side",
            "faults":[{"code":"trunk_lean","severity":"minor","params":{"max_deg":30}}]},
  "push_up": {"type":"reps","joints":["shoulder","elbow","wrist"],"direction":"decrease","start":155,"target":100,"min_rep_s":1.0,"view":"side",
            "faults":[{"code":"hip_sag","severity":"major","params":{"min_deg":155},"phase":"always"},
                      {"code":"hip_pike","severity":"minor","params":{"min_deg":155},"phase":"always"}]},
  "bicep_curl": {"type":"reps","joints":["shoulder","elbow","wrist"],"direction":"decrease","start":150,"target":65,"min_rep_s":1.2,"view":"side",
            "faults":[{"code":"elbow_drift","severity":"minor","params":{"max_deg":30}},
                      {"code":"trunk_lean","severity":"minor","params":{"max_deg":15}}]},
  "shoulder_press": {"type":"reps","joints":["shoulder","elbow","wrist"],"direction":"increase","start":100,"target":155,"min_rep_s":1.0,"view":"front",
            "faults":[{"code":"trunk_lean","severity":"minor","params":{"max_deg":15}},
                      {"code":"shoulder_tilt","severity":"minor","params":{"max_deg":10}},
                      {"code":"asymmetry","severity":"minor","params":{"joints":["shoulder","elbow","wrist"],"max_deg":25}}]},
  "lateral_raise": {"type":"reps","joints":["hip","shoulder","elbow"],"direction":"increase","start":30,"target":75,"min_rep_s":1.2,"view":"front",
            "faults":[{"code":"shoulder_tilt","severity":"minor","params":{"max_deg":10}},
                      {"code":"trunk_lean","severity":"minor","params":{"max_deg":15}}]},
  "glute_bridge": {"type":"reps","joints":["shoulder","hip","knee"],"direction":"increase","start":140,"target":165,"min_rep_s":1.0,"view":"side","faults":[]},
  "sit_to_stand": {"type":"reps","joints":["hip","knee","ankle"],"direction":"increase","start":115,"target":160,"min_rep_s":0.8,"view":"side","faults":[]},
  "plank": {"type":"hold","joints":["shoulder","hip","ankle"],"hold_range":[155,180],"view":"side",
            "faults":[{"code":"hip_sag","severity":"major","params":{"min_deg":150}},
                      {"code":"hip_pike","severity":"minor","params":{"min_deg":155}}]},
  "wall_sit": {"type":"hold","joints":["hip","knee","ankle"],"hold_range":[75,115],"view":"side","faults":[]},
 },
 "fault_text": {
  "knee_valgus": {"ar":"الركبتان تنهاران للداخل. ادفع الركبتين للخارج باتجاه أصابع القدم.","en":"Knees caving in. Push knees out over your toes."},
  "trunk_lean": {"ar":"الجذع يميل كثيراً. ارفع الصدر وحافظ على ظهر مستقيم.","en":"Too much forward lean. Lift your chest and keep a neutral spine."},
  "asymmetry": {"ar":"الحركة غير متساوية بين الجانبين. وزّع الوزن بالتساوي.","en":"Left and right are uneven. Distribute the load evenly."},
  "hip_sag": {"ar":"الورك منخفض. شد البطن والألوية لاستقامة الجسم.","en":"Hips sagging. Brace abs and glutes to straighten your body."},
  "hip_pike": {"ar":"الورك مرتفع. أنزل الورك ليستقيم الجسم.","en":"Hips too high. Lower them into a straight line."},
  "elbow_drift": {"ar":"المرفق يتحرك للأمام. ثبّت المرفق بجانب الجسم.","en":"Elbow drifting forward. Pin it to your side."},
  "shoulder_tilt": {"ar":"الكتفان غير متوازيين. ارفع الذراعين بالتساوي.","en":"Shoulders uneven. Move both arms evenly."},
  "too_fast": {"ar":"الحركة سريعة. أبطئ وتحكم بالنزول.","en":"Too fast. Slow down and control the descent."},
  "incomplete_rom": {"ar":"المدى الحركي غير مكتمل. انزل أكثر إن كان ذلك مريحاً.","en":"Incomplete range. Go a little deeper if comfortable."}
 }
}

# ----------------------------------------------------------------- tests
tests = [
 dict(id="chair_stand_30s",name_ar="اختبار الجلوس والوقوف 30 ثانية",name_en="30-second chair stand",method="camera",camera_rule="sit_to_stand",unit="reps",better="higher",duration_s=30,
      reference="Jones, Rikli & Beam (1999) Res Q Exerc Sport 70(2):113-119",instructions_ar="اجلس على كرسي ثابت مستند للحائط والذراعان على الصدر، وقف واجلس بأكبر عدد خلال 30 ثانية."),
 dict(id="pushup_test",name_ar="اختبار التحمل العضلي (الضغط)",name_en="Push-up endurance test",method="camera",camera_rule="push_up",unit="reps",better="higher",duration_s=None,
      reference="ACSM Guidelines 11th ed.",instructions_ar="أدِّ أكبر عدد من تكرارات الضغط الصحيحة دون توقف (أو على الركبتين/المائل حسب المستوى)."),
 dict(id="plank_hold",name_ar="اختبار الثبات (البلانك)",name_en="Plank hold",method="camera",camera_rule="plank",unit="s",better="higher",duration_s=None,
      reference="McGill core endurance principles",instructions_ar="اثبت في وضع البلانك بأفضل استقامة ممكنة، ويتوقف العداد عند هبوط الورك."),
 dict(id="single_leg_balance",name_ar="اختبار التوازن على رجل واحدة",name_en="Single-leg stance",method="manual_timer",camera_rule=None,unit="s",better="higher",duration_s=30,
      reference="Springer et al. (2007) J Geriatr Phys Ther 30(1):8-15",instructions_ar="قف بجانب سند وارفع قدماً، ويوقف المرافق المؤقت عند لمس الأرض أو السند."),
 dict(id="sit_and_reach",name_ar="اختبار المرونة (الجلوس ومد الذراعين)",name_en="Chair sit-and-reach",method="manual",camera_rule=None,unit="cm",better="higher",duration_s=None,
      reference="Rikli & Jones Senior Fitness Test (2013)",instructions_ar="قِس المسافة بين أطراف الأصابع وأصابع القدم بالمسطرة (سالب إذا لم تصل)."),
 dict(id="six_min_walk",name_ar="اختبار المشي 6 دقائق",name_en="6-minute walk test",method="device",camera_rule=None,unit="m",better="higher",duration_s=360,
      reference="ATS Statement (2002) Am J Respir Crit Care Med 166:111-117",instructions_ar="امشِ بأسرع وتيرة آمنة 6 دقائق؛ تُقدّر المسافة بالـGPS في الخارج أو تُدخل يدوياً من ممر مقاس. يحتاج إشرافاً لمرضى القلب والرئة."),
 dict(id="two_min_step",name_ar="اختبار الخطوة دقيقتين",name_en="2-minute step test",method="manual",camera_rule=None,unit="steps",better="higher",duration_s=120,
      reference="Rikli & Jones Senior Fitness Test (2013)",instructions_ar="ارفع الركبتين بالتبادل لمنتصف المسافة بين الركبة والورك وعدّ مرات رفع الركبة اليمنى."),
 dict(id="shoulder_flexion_rom",name_ar="اختبار المدى الحركي لثني الكتف",name_en="Shoulder flexion ROM (estimate)",method="camera",camera_rule="rom:hip,shoulder,elbow",unit="deg",better="higher",duration_s=None,
      reference="Visual estimate; goniometry by a specialist is the reference standard",instructions_ar="قف جانبياً للكاميرا وارفع الذراع للأمام لأعلى مدى مريح وثبت ثانيتين."),
 dict(id="knee_flexion_rom",name_ar="اختبار المدى الحركي لثني الركبة",name_en="Knee flexion ROM (estimate)",method="camera",camera_rule="rom:hip,knee,ankle",unit="deg",better="lower",duration_s=None,
      reference="Visual estimate; goniometry by a specialist is the reference standard",instructions_ar="استلقِ جانبياً للكاميرا واثنِ الركبة لأقصى مدى مريح."),
 dict(id="posture_assessment",name_ar="تقييم القوام",name_en="Posture assessment",method="camera_photo",camera_rule=None,unit="",better=None,duration_s=None,
      reference="Visual screening only — not a diagnosis",instructions_ar="التقط صورة أمامية وجانبية لكامل الجسم بإضاءة جيدة وملابس مناسبة."),
 dict(id="adl_assessment",name_ar="تقييم الأنشطة اليومية",name_en="Activities of daily living (self-report)",method="questionnaire",camera_rule=None,unit="score",better="higher",duration_s=None,
      reference="Self-report screening adapted for app use; formal ADL scales require a specialist",instructions_ar="قيّم سهولة أداء كل نشاط من 0 (لا أستطيع) إلى 4 (بسهولة)."),
 dict(id="bilateral_compare",name_ar="مقارنة الأداء بين الجانبين",name_en="Left/right comparison",method="camera",camera_rule="rom:hip,knee,ankle",unit="deg",better=None,duration_s=None,
      reference="Visual estimate",instructions_ar="أدِّ الحركة بكل جانب على حدة أمام الكاميرا لمقارنة المدى الحركي."),
 dict(id="hr_resting",name_ar="نبض الراحة",name_en="Resting heart rate",method="device",camera_rule=None,unit="bpm",better="lower",duration_s=60,
      reference="Requires a Bluetooth HR strap/watch or Health Connect; never estimated from the camera",instructions_ar="اربط حزام نبض Bluetooth أو استورد من Health Connect، أو أدخل القياس يدوياً من جهاز موثوق."),
]

adl_items = [
 {"id":"dressing","ar":"ارتداء الملابس"},{"id":"bathing","ar":"الاستحمام"},{"id":"stairs","ar":"صعود الدرج"},
 {"id":"rise_chair","ar":"النهوض من الكرسي"},{"id":"carry_bag","ar":"حمل كيس مشتريات"},{"id":"walk_500","ar":"المشي 500 متر"},
 {"id":"reach_shelf","ar":"الوصول إلى رف مرتفع"},{"id":"floor_pickup","ar":"التقاط شيء من الأرض"},
]

# ----------------------------------------------------------------- validate
def validate():
    err = []
    for e in exercises:
        for m in e["primary"] + e["secondary"]:
            if m not in MIDS: err.append(f"{e['id']}: unknown muscle {m}")
        for a in e["alternatives"]:
            if a not in EIDS: err.append(f"{e['id']}: unknown alternative {a}")
        if e["camera_rule"] and e["camera_rule"] not in pose_rules["rules"]:
            err.append(f"{e['id']}: unknown camera rule {e['camera_rule']}")
    for m in muscles:
        for a in m["assisting"]:
            if a not in MIDS: err.append(f"{m['id']}: unknown assisting {a}")
        if not any(m["id"] in e["primary"] for e in exercises):
            err.append(f"muscle {m['id']} has no primary exercise")
    for code in {f["code"] for r in pose_rules["rules"].values() for f in r["faults"]}:
        if code not in pose_rules["fault_text"]: err.append(f"no text for fault {code}")
    if len(EIDS) != len(exercises): err.append("duplicate exercise id")
    return err

if __name__ == "__main__":
    errs = validate()
    if errs:
        print("\n".join(errs)); sys.exit(1)
    os.makedirs(OUT, exist_ok=True)
    w = lambda n, o: json.dump(o, open(os.path.join(OUT, n), "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    w("muscles.json", {"version": 1, "muscles": muscles})
    w("exercises.json", {"version": 1, "exercises": exercises})
    w("pose_rules.json", pose_rules)
    w("tests.json", {"version": 1, "tests": tests, "adl_items": adl_items})
    print(f"OK: {len(muscles)} muscles, {len(exercises)} exercises, {len(pose_rules['rules'])} camera rules, {len(tests)} tests")
