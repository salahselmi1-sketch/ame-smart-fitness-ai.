"""Mirror of lib/engines/safety_engine.dart (decision codes only)."""
EMERGENCY = {'chest_pain', 'fainting', 'severe_breathlessness', 'sudden_neuro', 'irregular_heartbeat_with_dizziness'}
KEYS = ['heart_condition', 'chest_pain_activity', 'dizziness_loss_balance', 'other_chronic', 'medication_chronic',
        'bone_joint_problem', 'supervised_only', 'pregnant', 'uncontrolled_bp', 'recent_surgery']
HARD = {'heart_condition', 'chest_pain_activity', 'dizziness_loss_balance', 'supervised_only', 'uncontrolled_bp', 'recent_surgery'}


def screen(answers, age=30):
    flags = [k for k in KEYS if answers.get(k) is True]
    if any(f in HARD for f in flags):
        return 'needsClearance', flags
    if flags or age >= 65:
        return 'caution', flags + (['age_65_plus'] if age >= 65 else [])
    return 'ok', []


def symptoms(s):
    em = [x for x in s if x in EMERGENCY]
    return ('emergency', em) if em else ('ok', [])


def pain(intensity, typ='dull'):
    if intensity >= 7 or typ in {'sharp', 'radiating', 'locking', 'swelling', 'numbness'}:
        return 'stop'
    if intensity >= 4:
        return 'caution'
    return 'ok'


def hiit_allowed(screening, level, age, conditions):
    if screening != 'ok' or level == 'beginner' or age >= 60:
        return False
    return not (set(conditions) & {'cardiovascular', 'hypertension', 'pregnancy', 'diabetes_uncontrolled'})


def rehab_protocol_usable(risk, approved_by):
    if risk == 'high':
        return bool(approved_by)
    return True
