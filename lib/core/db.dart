// Local SQLite storage (offline-first). Flexible records keep a JSON payload
// column so the schema can evolve without destructive migrations.
import 'dart:convert';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

class AppDb {
  static const int schemaVersion = 1;
  final Database db;
  AppDb._(this.db);

  static Future<AppDb> open({String name = 'ame_fitness.db'}) async {
    final dir = await getDatabasesPath();
    final db = await openDatabase(
      p.join(dir, name),
      version: schemaVersion,
      onCreate: (d, v) async {
        for (final s in schema) {
          await d.execute(s);
        }
      },
    );
    return AppDb._(db);
  }

  static const List<String> schema = [
    '''CREATE TABLE users(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL,
       role TEXT NOT NULL, secret_hash TEXT, active INTEGER NOT NULL DEFAULT 1,
       created_at TEXT NOT NULL)''',
    'CREATE TABLE profiles(user_id INTEGER PRIMARY KEY, data TEXT NOT NULL, updated_at TEXT NOT NULL)',
    // Generic time-series records: kind = weight|measure|workout_set|session|meal|water|daily|pain|fault|test|symptom|steps|hr|activity
    '''CREATE TABLE records(id INTEGER PRIMARY KEY AUTOINCREMENT, user_id INTEGER NOT NULL,
       kind TEXT NOT NULL, ts TEXT NOT NULL, data TEXT NOT NULL, source TEXT NOT NULL DEFAULT 'manual',
       synced INTEGER NOT NULL DEFAULT 0)''',
    'CREATE INDEX idx_records ON records(user_id, kind, ts)',
    '''CREATE TABLE plans(id INTEGER PRIMARY KEY AUTOINCREMENT, user_id INTEGER NOT NULL,
       kind TEXT NOT NULL, created_at TEXT NOT NULL, active INTEGER NOT NULL, data TEXT NOT NULL)''',
    // Editable content overrides (exercises, foods, rules, protocols, pose_rules) with versions
    '''CREATE TABLE content(id INTEGER PRIMARY KEY AUTOINCREMENT, entity TEXT NOT NULL,
       entity_id TEXT NOT NULL, version INTEGER NOT NULL, data TEXT NOT NULL, status TEXT NOT NULL,
       actor TEXT NOT NULL, ts TEXT NOT NULL, reason TEXT)''',
    'CREATE INDEX idx_content ON content(entity, entity_id, version)',
    '''CREATE TABLE audit(id INTEGER PRIMARY KEY AUTOINCREMENT, ts TEXT NOT NULL, actor TEXT NOT NULL,
       action TEXT NOT NULL, entity TEXT, before TEXT, after TEXT)''',
    'CREATE TABLE settings(key TEXT PRIMARY KEY, value TEXT NOT NULL)',
    '''CREATE TABLE grants(id INTEGER PRIMARY KEY AUTOINCREMENT, client_id INTEGER NOT NULL,
       grantee_id INTEGER NOT NULL, scope TEXT NOT NULL, revoked INTEGER NOT NULL DEFAULT 0, ts TEXT NOT NULL)''',
    '''CREATE TABLE contacts(id INTEGER PRIMARY KEY AUTOINCREMENT, data TEXT NOT NULL)''',
    '''CREATE TABLE reminders(id INTEGER PRIMARY KEY AUTOINCREMENT, user_id INTEGER NOT NULL,
       data TEXT NOT NULL, enabled INTEGER NOT NULL DEFAULT 1)''',
    '''CREATE TABLE rehab_cases(id INTEGER PRIMARY KEY AUTOINCREMENT, patient_id INTEGER NOT NULL,
       therapist_id INTEGER NOT NULL, data TEXT NOT NULL, updated_at TEXT NOT NULL)''',
    '''CREATE TABLE photos(id INTEGER PRIMARY KEY AUTOINCREMENT, user_id INTEGER NOT NULL, ts TEXT NOT NULL,
       view TEXT NOT NULL, path TEXT NOT NULL)''',
    '''CREATE TABLE error_log(id INTEGER PRIMARY KEY AUTOINCREMENT, ts TEXT NOT NULL, message TEXT NOT NULL,
       stack TEXT)''',
  ];

  String _now() => DateTime.now().toIso8601String();

  // ---------- users
  Future<int> addUser(String name, String role, String? secretHash) => db.insert('users',
      {'name': name, 'role': role, 'secret_hash': secretHash, 'created_at': _now()});
  Future<List<Map<String, Object?>>> users() => db.query('users', orderBy: 'id');
  Future<void> updateUser(int id, Map<String, Object?> v) =>
      db.update('users', v, where: 'id=?', whereArgs: [id]);
  Future<void> deleteUserData(int id) async {
    await db.transaction((t) async {
      for (final tb in ['records', 'plans', 'reminders', 'photos']) {
        await t.delete(tb, where: 'user_id=?', whereArgs: [id]);
      }
      await t.delete('profiles', where: 'user_id=?', whereArgs: [id]);
      await t.delete('grants', where: 'client_id=? OR grantee_id=?', whereArgs: [id, id]);
      await t.delete('users', where: 'id=?', whereArgs: [id]);
    });
  }

  // ---------- profile
  Future<Map<String, dynamic>?> profile(int userId) async {
    final r = await db.query('profiles', where: 'user_id=?', whereArgs: [userId]);
    return r.isEmpty ? null : jsonDecode(r.first['data'] as String) as Map<String, dynamic>;
  }

  Future<void> saveProfile(int userId, Map<String, dynamic> data) => db.insert(
      'profiles', {'user_id': userId, 'data': jsonEncode(data), 'updated_at': _now()},
      conflictAlgorithm: ConflictAlgorithm.replace);

  // ---------- records
  Future<int> addRecord(int userId, String kind, Map<String, dynamic> data,
          {DateTime? ts, String source = 'manual'}) =>
      db.insert('records', {
        'user_id': userId,
        'kind': kind,
        'ts': (ts ?? DateTime.now()).toIso8601String(),
        'data': jsonEncode(data),
        'source': source,
      });

  Future<List<Map<String, dynamic>>> records(int userId, String kind,
      {DateTime? since, int? limit}) async {
    final where = StringBuffer('user_id=? AND kind=?');
    final args = <Object>[userId, kind];
    if (since != null) {
      where.write(' AND ts>=?');
      args.add(since.toIso8601String());
    }
    final r = await db.query('records',
        where: where.toString(), whereArgs: args, orderBy: 'ts DESC', limit: limit);
    return r
        .map((e) => {
              'id': e['id'],
              'ts': DateTime.parse(e['ts'] as String),
              'source': e['source'],
              ...jsonDecode(e['data'] as String) as Map<String, dynamic>,
            })
        .toList();
  }

  Future<void> deleteRecord(int id) => db.delete('records', where: 'id=?', whereArgs: [id]);

  // ---------- plans
  Future<int> savePlan(int userId, String kind, Map<String, dynamic> data) async {
    return db.transaction((t) async {
      await t.update('plans', {'active': 0}, where: 'user_id=? AND kind=?', whereArgs: [userId, kind]);
      return t.insert('plans', {
        'user_id': userId,
        'kind': kind,
        'created_at': _now(),
        'active': 1,
        'data': jsonEncode(data),
      });
    });
  }

  Future<Map<String, dynamic>?> activePlan(int userId, String kind) async {
    final r = await db.query('plans',
        where: 'user_id=? AND kind=? AND active=1', whereArgs: [userId, kind], limit: 1);
    return r.isEmpty ? null : jsonDecode(r.first['data'] as String) as Map<String, dynamic>;
  }

  // ---------- content versions
  Future<Map<String, dynamic>?> latestContent(String entity, String id) async {
    final r = await db.query('content',
        where: 'entity=? AND entity_id=?', whereArgs: [entity, id], orderBy: 'version DESC', limit: 1);
    if (r.isEmpty) return null;
    return {
      'version': r.first['version'],
      'status': r.first['status'],
      'actor': r.first['actor'],
      'ts': r.first['ts'],
      'data': jsonDecode(r.first['data'] as String),
    };
  }

  Future<List<Map<String, Object?>>> contentHistory(String entity, String id) => db.query('content',
      where: 'entity=? AND entity_id=?', whereArgs: [entity, id], orderBy: 'version DESC');

  Future<List<Map<String, dynamic>>> allLatestContent(String entity) async {
    final r = await db.rawQuery(
        'SELECT c.* FROM content c JOIN (SELECT entity_id, MAX(version) v FROM content WHERE entity=? GROUP BY entity_id) m '
        'ON c.entity_id=m.entity_id AND c.version=m.v WHERE c.entity=?',
        [entity, entity]);
    return r
        .map((e) => {
              'entity_id': e['entity_id'],
              'status': e['status'],
              'data': jsonDecode(e['data'] as String),
            })
        .toList();
  }

  Future<int> putContent(String entity, String id, Object data,
      {required String actor, String status = 'approved', String reason = ''}) async {
    final cur = await latestContent(entity, id);
    final v = ((cur?['version'] as int?) ?? 0) + 1;
    await db.insert('content', {
      'entity': entity,
      'entity_id': id,
      'version': v,
      'data': jsonEncode(data),
      'status': status,
      'actor': actor,
      'ts': _now(),
      'reason': reason,
    });
    await audit(actor, 'content_put', '$entity/$id',
        before: cur == null ? null : jsonEncode(cur['data']), after: jsonEncode(data));
    return v;
  }

  // ---------- audit / settings / errors
  Future<void> audit(String actor, String action, String? entity,
          {String? before, String? after}) =>
      db.insert('audit', {
        'ts': _now(),
        'actor': actor,
        'action': action,
        'entity': entity,
        'before': before,
        'after': after,
      });
  Future<List<Map<String, Object?>>> auditLog({int limit = 300}) =>
      db.query('audit', orderBy: 'id DESC', limit: limit);

  Future<String?> setting(String key) async {
    final r = await db.query('settings', where: 'key=?', whereArgs: [key]);
    return r.isEmpty ? null : r.first['value'] as String;
  }

  Future<void> setSetting(String key, String value) => db.insert('settings', {'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace);

  Future<void> logError(String msg, String? stack) =>
      db.insert('error_log', {'ts': _now(), 'message': msg, 'stack': stack});
  Future<List<Map<String, Object?>>> errors() => db.query('error_log', orderBy: 'id DESC', limit: 200);

  // ---------- generic JSON tables
  Future<List<Map<String, dynamic>>> jsonRows(String table, {String? where, List<Object?>? args}) async {
    final r = await db.query(table, where: where, whereArgs: args, orderBy: 'id');
    return r.map((e) {
      final m = <String, dynamic>{...e};
      m['data'] = jsonDecode(e['data'] as String);
      return m;
    }).toList();
  }

  /// Insert a row whose payload lives in a JSON `data` column.
  Future<int> insertJson(String table, Map<String, dynamic> data, {Map<String, Object?> extra = const {}}) =>
      db.insert(table, {...extra, 'data': jsonEncode(data)});

  Future<void> updateJson(String table, int id, Map<String, dynamic> data,
          {Map<String, Object?> extra = const {}}) =>
      db.update(table, {...extra, 'data': jsonEncode(data)}, where: 'id=?', whereArgs: [id]);

  Future<void> deleteRow(String table, int id) => db.delete(table, where: 'id=?', whereArgs: [id]);

  // ---------- consent grants (client → professional)
  Future<int> addGrant(int clientId, int granteeId, String scope) => db.insert('grants',
      {'client_id': clientId, 'grantee_id': granteeId, 'scope': scope, 'revoked': 0, 'ts': _now()});
  Future<void> revokeGrant(int id) => db.update('grants', {'revoked': 1}, where: 'id=?', whereArgs: [id]);
  Future<List<Map<String, dynamic>>> grants() async => (await db.query('grants', orderBy: 'id'))
      .map((g) => {...g, 'revoked': g['revoked'] == 1})
      .toList();

  // ---------- progress photos (stored in app-private storage only)
  Future<int> addPhoto(int userId, String view, String path) =>
      db.insert('photos', {'user_id': userId, 'ts': _now(), 'view': view, 'path': path});
  Future<List<Map<String, Object?>>> photos(int userId) =>
      db.query('photos', where: 'user_id=?', whereArgs: [userId], orderBy: 'ts DESC');
  Future<void> deletePhoto(int id) => db.delete('photos', where: 'id=?', whereArgs: [id]);

  /// Records not yet pushed to the server (optional sync).
  Future<List<Map<String, Object?>>> unsynced(int userId, {int limit = 500}) =>
      db.query('records', where: 'user_id=? AND synced=0', whereArgs: [userId], limit: limit);
  Future<void> markSynced(List<int> ids) async {
    if (ids.isEmpty) return;
    await db.update('records', {'synced': 1}, where: 'id IN (${List.filled(ids.length, '?').join(',')})', whereArgs: ids);
  }

  // ---------- backup (entire DB as JSON; encrypted by BackupService)
  static const backupTables = [
    'users', 'profiles', 'records', 'plans', 'content', 'audit', 'settings', 'grants',
    'contacts', 'reminders', 'rehab_cases', 'photos',
  ];

  Future<Map<String, dynamic>> exportAll() async {
    final out = <String, dynamic>{'schema': schemaVersion, 'exported_at': _now()};
    for (final t in backupTables) {
      out[t] = await db.query(t);
    }
    return out;
  }

  Future<void> importAll(Map<String, dynamic> data) async {
    if (data['schema'] != schemaVersion) {
      throw StateError('Backup schema ${data['schema']} != $schemaVersion');
    }
    await db.transaction((t) async {
      for (final tb in backupTables) {
        await t.delete(tb);
        for (final row in (data[tb] as List? ?? const [])) {
          await t.insert(tb, Map<String, Object?>.from(row as Map));
        }
      }
    });
  }
}
