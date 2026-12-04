// Cross-implementation crypto: hashes and backups produced by Python
// (server / tools/decrypt_backup.py) must verify/decrypt in the app.
import 'dart:convert';
import 'package:ame_smart_fitness_ai/core/secure.dart';
import 'package:ame_smart_fitness_ai/engines/admin_engine.dart';
import 'package:flutter_test/flutter_test.dart';
import 'vectors.dart';

void main() {
  final v = loadJson('test_vectors/security_vectors.json') as Map;
  for (final h in v['pbkdf2'] as List) {
    test('PBKDF2 from Python verifies in Dart: ${h['secret']}', () {
      expect(Pbkdf2.verify(h['secret'] as String, h['stored'] as String), isTrue);
      expect(Pbkdf2.verify('wrong', h['stored'] as String), isFalse);
    });
  }
  test('Backup encrypted by Python decrypts in Dart', () async {
    final b = v['backup'] as Map;
    final clear = await SecureBox.decryptBackup(base64Decode(b['blob_b64'] as String), b['password'] as String);
    expect(utf8.decode(clear), b['clear']);
  });
  test('Dart backup round-trip and wrong password rejected', () async {
    final enc = await SecureBox.encryptBackup(utf8.encode('{"a":1}'), 'pw-12345678');
    expect(utf8.decode(await SecureBox.decryptBackup(enc, 'pw-12345678')), '{"a":1}');
    expect(() => SecureBox.decryptBackup(enc, 'bad-password'), throwsA(anything));
  });
}
