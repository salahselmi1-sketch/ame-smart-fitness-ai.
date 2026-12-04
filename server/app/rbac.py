"""Mirror of the app's role → permission table (lib/engines/admin_engine.dart)."""
ROLES = ['superAdmin', 'admin', 'coach', 'occupationalTherapist', 'physiotherapist', 'dietitian', 'user']
P = {
    'superAdmin': {'manage_users', 'manage_roles', 'edit_exercises', 'edit_foods', 'edit_rules', 'edit_ai_policy',
                   'manage_api_keys', 'toggle_modules', 'approve_content', 'approve_rehab_protocol', 'edit_sport_protocols',
                   'edit_rehab_protocols', 'view_audit', 'backup_restore', 'manage_directory', 'manage_notifications',
                   'manage_subscriptions', 'rollback', 'use_app'},
    'admin': {'manage_users', 'edit_exercises', 'edit_foods', 'approve_content', 'edit_sport_protocols', 'view_audit',
              'manage_directory', 'manage_notifications', 'use_app'},
    'coach': {'view_assigned_clients', 'write_client_plan', 'edit_sport_protocols', 'use_app'},
    'occupationalTherapist': {'view_assigned_clients', 'manage_rehab_cases', 'approve_rehab_protocol', 'edit_rehab_protocols', 'use_app'},
    'physiotherapist': {'view_assigned_clients', 'manage_rehab_cases', 'approve_rehab_protocol', 'edit_rehab_protocols', 'use_app'},
    'dietitian': {'view_assigned_clients', 'write_client_nutrition', 'edit_foods', 'use_app'},
    'user': {'use_app'},
}


def can(role: str, perm: str) -> bool:
    return perm in P.get(role, set())


def can_assign_role(actor: str, target: str) -> bool:
    if actor == 'superAdmin':
        return True
    if actor == 'admin':
        return target not in ('superAdmin', 'admin')
    return False


def can_access_client(actor_role, actor_id, client_id, scope, grants) -> bool:
    if actor_id == client_id:
        return True
    if not can(actor_role, 'view_assigned_clients') and actor_role != 'superAdmin':
        return False
    return any(g['client_id'] == client_id and g['grantee_id'] == actor_id and not g.get('revoked')
               and g['scope'] in (scope, 'all') for g in grants)
