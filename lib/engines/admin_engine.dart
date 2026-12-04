// AME Administration Engine — RBAC, credential hashing, AI policy guard.
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:crypto/crypto.dart';

enum Role { superAdmin, admin, coach, occupationalTherapist, physiotherapist, dietitian, user }

Role roleFromName(String s) =>
    Role.values.firstWhere((r) => r.name == s, orElse: () => Role.user);

/// Permission catalogue.
abstract class Perm {
  static const manageUsers = 'manage_users';
  static const manageRoles = 'manage_roles';
  static const editExercises = 'edit_exercises';
  static const editFoods = 'edit_foods';
  static const editRules = 'edit_rules';
  static const editAiPolicy = 'edit_ai_policy';
  static const manageApiKeys = 'manage_api_keys';
  static const toggleModules = 'toggle_modules';
  static const approveContent = 'approve_content';
  static const approveRehabProtocol = 'approve_rehab_protocol';
  static const editSportProtocols = 'edit_sport_protocols';
  static const editRehabProtocols = 'edit_rehab_protocols';
  static const viewAudit = 'view_audit';
  static const backupRestore = 'backup_restore';
  static const viewAssignedClients = 'view_assigned_clients';
  static const writeClientPlan = 'write_client_plan';
  static const writeClientNutrition = 'write_client_nutrition';
  static const manageRehabCases = 'manage_rehab_cases';
  static const manageDirectory = 'manage_directory';
  static const manageNotifications = 'manage_notifications';
  static const manageSubscriptions = 'manage_subscriptions';
  static const rollback = 'rollback';
  static const useApp = 'use_app';
}

const Map<Role, Set<String>> rolePermissions = {
  Role.superAdmin: {
    Perm.manageUsers, Perm.manageRoles, Perm.editExercises, Perm.editFoods, Perm.editRules,
    Perm.editAiPolicy, Perm.manageApiKeys, Perm.toggleModules, Perm.approveContent,
    Perm.approveRehabProtocol, Perm.editSportProtocols, Perm.editRehabProtocols, Perm.viewAudit,
    Perm.backupRestore, Perm.manageDirectory, Perm.manageNotifications, Perm.manageSubscriptions,
    Perm.rollback, Perm.useApp,
  },
  Role.admin: {
    Perm.manageUsers, Perm.editExercises, Perm.editFoods, Perm.approveContent,
    Perm.editSportProtocols, Perm.viewAudit, Perm.manageDirectory, Perm.manageNotifications,
    Perm.useApp,
  },
  Role.coach: {Perm.viewAssignedClients, Perm.writeClientPlan, Perm.editSportProtocols, Perm.useApp},
  Role.occupationalTherapist: {
    Perm.viewAssignedClients, Perm.manageRehabCases, Perm.approveRehabProtocol,
    Perm.editRehabProtocols, Perm.useApp,
  },
  Role.physiotherapist: {
    Perm.viewAssignedClients, Perm.manageRehabCases, Perm.approveRehabProtocol,
    Perm.editRehabProtocols, Perm.useApp,
  },
  Role.dietitian: {Perm.viewAssignedClients, Perm.writeClientNutrition, Perm.editFoods, Perm.useApp},
  Role.user: {Perm.useApp},
};

class Rbac {
  static bool can(Role r, String perm) => rolePermissions[r]?.contains(perm) ?? false;

  /// A professional may read a client's data only with an active consent
  /// (grant) from that client covering the requested scope.
  static bool canAccessClient({
    required Role actorRole,
    required int actorId,
    required int clientId,
    required String scope, // 'training' | 'nutrition' | 'rehab' | 'all'
    required List<Map<String, dynamic>> grants, // {client_id, grantee_id, scope, revoked}
  }) {
    if (actorId == clientId) return true;
    // Note: even the owner (super admin) needs a grant to read a client's
    // personal/clinical detail; aggregated, de-identified stats are separate.
    if (!can(actorRole, Perm.viewAssignedClients) && actorRole != Role.superAdmin) return false;
    return grants.any((g) =>
        g['client_id'] == clientId &&
        g['grantee_id'] == actorId &&
        g['revoked'] != true &&
        (g['scope'] == scope || g['scope'] == 'all'));
  }

  /// Only the super admin can create another super admin or change roles.
  static bool canAssignRole(Role actor, Role target) {
    if (actor == Role.superAdmin) return true;
    if (actor == Role.admin) return target != Role.superAdmin && target != Role.admin;
    return false;
  }
}

/// PBKDF2-HMAC-SHA256 (RFC 8018).
class Pbkdf2 {
  static List<int> derive(List<int> password, List<int> salt, int iterations, int length) {
    final hmac = Hmac(sha256, password);
    final out = <int>[];
    var block = 1;
    while (out.length < length) {
      final s = Uint8List.fromList([
        ...salt,
        (block >> 24) & 0xff,
        (block >> 16) & 0xff,
        (block >> 8) & 0xff,
        block & 0xff,
      ]);
      var u = hmac.convert(s).bytes;
      final t = List<int>.from(u);
      for (var i = 1; i < iterations; i++) {
        u = hmac.convert(u).bytes;
        for (var j = 0; j < t.length; j++) {
          t[j] ^= u[j];
        }
      }
      out.addAll(t);
      block++;
    }
    return out.sublist(0, length);
  }

  static const int defaultIterations = 60000;

  static String hashSecret(String secret, {List<int>? salt, int iterations = defaultIterations}) {
    final rnd = math.Random.secure();
    final s = salt ?? List<int>.generate(16, (_) => rnd.nextInt(256));
    final dk = derive(utf8.encode(secret), s, iterations, 32);
    return 'pbkdf2_sha256\$$iterations\$${base64Encode(s)}\$${base64Encode(dk)}';
  }

  static bool verify(String secret, String stored) {
    final parts = stored.split('\$');
    if (parts.length != 4 || parts[0] != 'pbkdf2_sha256') return false;
    final it = int.tryParse(parts[1]);
    if (it == null) return false;
    final salt = base64Decode(parts[2]);
    final expected = base64Decode(parts[3]);
    final dk = derive(utf8.encode(secret), salt, it, expected.length);
    var diff = 0;
    for (var i = 0; i < dk.length; i++) {
      diff |= dk[i] ^ expected[i];
    }
    return diff == 0;
  }
}

/// AI policy. The AI is advisory only: it can explain and summarise, but
/// every capability that changes data, rules, permissions or safety limits is
/// structurally unavailable to it. Owner can narrow (never widen beyond this).
class AiPolicy {
  static const Set<String> maxCapabilities = {
    'explain_recommendation',
    'answer_exercise_question',
    'summarize_progress',
    'motivational_message',
    'draft_plan_for_review', // produces a draft that a human must approve
  };
  static const Set<String> forbidden = {
    'edit_rules',
    'edit_permissions',
    'edit_safety_limits',
    'assign_rehab_protocol',
    'diagnose',
    'prescribe_medication',
    'modify_plan_directly',
  };

  final Set<String> enabled;
  final String systemInstructions;
  final String provider; // 'none' | 'server_proxy'
  AiPolicy({required Set<String> enabled, this.systemInstructions = '', this.provider = 'none'})
      : enabled = enabled.intersection(maxCapabilities);

  bool allows(String capability) =>
      !forbidden.contains(capability) && enabled.contains(capability);

  Map<String, dynamic> toJson() => {
        'enabled': enabled.toList()..sort(),
        'system_instructions': systemInstructions,
        'provider': provider,
      };
  factory AiPolicy.fromJson(Map<String, dynamic> j) => AiPolicy(
        enabled: ((j['enabled'] as List?) ?? const []).cast<String>().toSet(),
        systemInstructions: j['system_instructions'] as String? ?? '',
        provider: j['provider'] as String? ?? 'none',
      );

  /// Locked preamble prepended to every AI request; the owner's instructions
  /// are appended after it and cannot override it.
  static const String lockedPreamble =
      'You are an advisory assistant inside AME Smart Fitness AI. You cannot change '
      'plans, rules, permissions or safety limits. You never diagnose or prescribe. '
      'If the user reports chest pain, fainting, severe breathlessness or sudden '
      'neurological symptoms, tell them to stop and seek emergency care. Base answers '
      'only on the data provided and state uncertainty.';

  String composeSystemPrompt() => '$lockedPreamble\n\nOwner instructions:\n$systemInstructions';
}

/// Simple audited version history for editable content (rules, exercises,
/// foods, protocols, settings). Supports rollback to any previous version.
class VersionedStore {
  final List<Map<String, dynamic>> history = []; // {entity, id, version, data, actor, ts, reason}

  Map<String, dynamic>? current(String entity, String id) {
    final h = history.where((e) => e['entity'] == entity && e['id'] == id).toList();
    return h.isEmpty ? null : h.last;
  }

  Map<String, dynamic> put(String entity, String id, Map<String, dynamic> data,
      {required String actor, String reason = ''}) {
    final cur = current(entity, id);
    final v = (cur?['version'] as int? ?? 0) + 1;
    final rec = {
      'entity': entity,
      'id': id,
      'version': v,
      'data': jsonDecode(jsonEncode(data)),
      'actor': actor,
      'ts': DateTime.now().toIso8601String(),
      'reason': reason,
    };
    history.add(rec);
    return rec;
  }

  Map<String, dynamic>? rollback(String entity, String id, int toVersion, {required String actor}) {
    final target = history.where(
        (e) => e['entity'] == entity && e['id'] == id && e['version'] == toVersion);
    if (target.isEmpty) return null;
    return put(entity, id, Map<String, dynamic>.from(target.first['data'] as Map),
        actor: actor, reason: 'rollback_to_v$toVersion');
  }
}
