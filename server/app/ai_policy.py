"""Server-side enforcement of the AI policy. The server holds the provider
key, re-checks the capability (never trusts the client) and always prepends
the locked safety preamble."""
MAX_CAPABILITIES = {'explain_recommendation', 'answer_exercise_question', 'summarize_progress',
                    'motivational_message', 'draft_plan_for_review'}
FORBIDDEN = {'edit_rules', 'edit_permissions', 'edit_safety_limits', 'assign_rehab_protocol', 'diagnose',
             'prescribe_medication', 'modify_plan_directly'}
LOCKED_PREAMBLE = (
    'You are an advisory assistant inside AME Smart Fitness AI. You cannot change plans, rules, permissions or '
    'safety limits. You never diagnose or prescribe. If the user reports chest pain, fainting, severe '
    'breathlessness or sudden neurological symptoms, tell them to stop and seek emergency care. Base answers '
    'only on the data provided and state uncertainty.')
EMERGENCY_TERMS = ('chest pain', 'ألم في الصدر', 'ألم الصدر', 'fainted', 'إغماء', 'can\'t breathe', 'ضيق تنفس شديد')


def allowed(policy: dict, capability: str) -> bool:
    enabled = set(policy.get('enabled', [])) & MAX_CAPABILITIES
    return capability not in FORBIDDEN and capability in enabled


def compose_system(policy: dict) -> str:
    # Client-supplied "system" text is ignored; only the owner's stored policy is used.
    return f"{LOCKED_PREAMBLE}\n\nOwner instructions:\n{policy.get('system_instructions', '')}"


def emergency_override(question: str) -> str | None:
    q = question.lower()
    if any(t in q for t in EMERGENCY_TERMS):
        return ('Stop exercising now and seek emergency medical help. / أوقف التمرين فوراً واطلب المساعدة الطبية العاجلة.')
    return None
