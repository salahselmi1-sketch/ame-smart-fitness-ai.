// File output, sharing, encrypted backup/restore, optional server sync and
// the AI assistant client (keys never stored in the APK — the owner's server
// holds provider keys and enforces the policy too).
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../core/db.dart';
import '../core/secure.dart';
import '../engines/admin_engine.dart';

class IoService {
  static Future<File> saveBytes(String name, Uint8List bytes) async {
    final dir = await getApplicationDocumentsDirectory();
    final out = Directory('${dir.path}/exports');
    if (!out.existsSync()) out.createSync(recursive: true);
    final f = File('${out.path}/$name');
    await f.writeAsBytes(bytes, flush: true);
    return f;
  }

  static Future<void> share(File f, {String? text}) =>
      Share.shareXFiles([XFile(f.path)], text: text);

  static Future<ByteData> arabicFont() => rootBundle.load('assets/fonts/DejaVuSans.ttf');

  static Future<File> backup(AppDb db, String password) async {
    final data = await db.exportAll();
    final enc = await SecureBox.encryptBackup(utf8.encode(jsonEncode(data)), password);
    final ts = DateTime.now().toIso8601String().replaceAll(':', '-').substring(0, 19);
    return saveBytes('ame_backup_$ts.amebk', enc);
  }

  static Future<void> restore(AppDb db, File f, String password) async {
    final clear = await SecureBox.decryptBackup(await f.readAsBytes(), password);
    await db.importAll(jsonDecode(utf8.decode(clear)) as Map<String, dynamic>);
  }

  static Future<List<File>> listBackups() async {
    final dir = await getApplicationDocumentsDirectory();
    final out = Directory('${dir.path}/exports');
    if (!out.existsSync()) return [];
    return out.listSync().whereType<File>().where((f) => f.path.endsWith('.amebk')).toList()
      ..sort((a, b) => b.path.compareTo(a.path));
  }
}

/// Optional sync with the owner's server (FastAPI, see /server).
class SyncService {
  final AppDb db;
  SyncService(this.db);

  Future<String?> _base() => db.setting('server_url');
  Future<String?> _token() => SecureBox.readSecret('server_token');

  Future<String?> login(String baseUrl, String username, String password) async {
    final r = await http
        .post(Uri.parse('$baseUrl/auth/login'),
            headers: {'content-type': 'application/json'},
            body: jsonEncode({'username': username, 'password': password}))
        .timeout(const Duration(seconds: 15));
    if (r.statusCode != 200) return 'HTTP ${r.statusCode}';
    final tok = (jsonDecode(r.body) as Map)['access_token'] as String;
    await db.setSetting('server_url', baseUrl);
    await SecureBox.writeSecret('server_token', tok);
    return null;
  }

  /// Push unsynced records; returns number pushed. Safe to call offline.
  Future<int> push(int userId) async {
    final base = await _base();
    final tok = await _token();
    if (base == null || tok == null) return 0;
    final rows = await db.db.query('records', where: 'user_id=? AND synced=0', whereArgs: [userId], limit: 500);
    if (rows.isEmpty) return 0;
    try {
      final r = await http
          .post(Uri.parse('$base/sync/push'),
              headers: {'content-type': 'application/json', 'authorization': 'Bearer $tok'},
              body: jsonEncode({'records': rows}))
          .timeout(const Duration(seconds: 20));
      if (r.statusCode != 200) return 0;
      final ids = rows.map((e) => e['id']).toList();
      await db.db.rawUpdate(
          'UPDATE records SET synced=1 WHERE id IN (${List.filled(ids.length, '?').join(',')})', ids);
      return ids.length;
    } on SocketException {
      return 0;
    }
  }
}

class AiService {
  final AppDb db;
  AiService(this.db);

  /// Sends a question + structured context to the owner's server. Returns
  /// null when disabled/offline — the app continues to work fully without AI.
  Future<String?> ask(AiPolicy policy, String capability, String question,
      Map<String, dynamic> context) async {
    if (policy.provider != 'server_proxy' || !policy.allows(capability)) return null;
    final base = await db.setting('server_url');
    final tok = await SecureBox.readSecret('server_token');
    if (base == null || tok == null) return null;
    try {
      final r = await http
          .post(Uri.parse('$base/ai/advise'),
              headers: {'content-type': 'application/json', 'authorization': 'Bearer $tok'},
              body: jsonEncode({
                'capability': capability,
                'system': policy.composeSystemPrompt(),
                'question': question,
                'context': context,
              }))
          .timeout(const Duration(seconds: 30));
      if (r.statusCode != 200) return null;
      return (jsonDecode(r.body) as Map)['answer'] as String?;
    } catch (_) {
      return null;
    }
  }
}
