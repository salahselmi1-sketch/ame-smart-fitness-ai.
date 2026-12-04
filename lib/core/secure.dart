// Encryption helpers: AES-256-GCM for backups (password-derived key) and for
// sensitive fields (device key kept in Android Keystore via secure storage).
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart' hide Pbkdf2;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../engines/admin_engine.dart';

class SecureBox {
  static final _algo = AesGcm.with256bits();
  static const _storage = FlutterSecureStorage(aOptions: AndroidOptions(encryptedSharedPreferences: true));
  static const _keyName = 'ame_field_key_v1';

  static Future<SecretKey> _deviceKey() async {
    var b64 = await _storage.read(key: _keyName);
    if (b64 == null) {
      final k = await _algo.newSecretKey();
      b64 = base64Encode(await k.extractBytes());
      await _storage.write(key: _keyName, value: b64);
    }
    return SecretKey(base64Decode(b64));
  }

  static Future<String> encryptField(String clear) async {
    final box = await _algo.encrypt(utf8.encode(clear), secretKey: await _deviceKey());
    return 'enc1:${base64Encode(box.concatenation())}';
  }

  static Future<String> decryptField(String value) async {
    if (!value.startsWith('enc1:')) return value;
    final box = SecretBox.fromConcatenation(base64Decode(value.substring(5)),
        nonceLength: 12, macLength: 16);
    return utf8.decode(await _algo.decrypt(box, secretKey: await _deviceKey()));
  }

  /// Backup format: "AMEBK1" | salt(16) | nonce+cipher+mac
  static Future<Uint8List> encryptBackup(List<int> clear, String password) async {
    final rnd = math.Random.secure();
    final salt = List<int>.generate(16, (_) => rnd.nextInt(256));
    final key = SecretKey(Pbkdf2.derive(utf8.encode(password), salt, 60000, 32));
    final box = await _algo.encrypt(clear, secretKey: key);
    return Uint8List.fromList([...utf8.encode('AMEBK1'), ...salt, ...box.concatenation()]);
  }

  static Future<List<int>> decryptBackup(List<int> data, String password) async {
    final magic = utf8.decode(data.sublist(0, 6));
    if (magic != 'AMEBK1') throw const FormatException('Not an AME backup file');
    final salt = data.sublist(6, 22);
    final key = SecretKey(Pbkdf2.derive(utf8.encode(password), salt, 60000, 32));
    final box = SecretBox.fromConcatenation(data.sublist(22), nonceLength: 12, macLength: 16);
    return _algo.decrypt(box, secretKey: key);
  }

  // Server tokens (never API keys of AI providers — those live on the server).
  static Future<void> writeSecret(String k, String v) => _storage.write(key: k, value: v);
  static Future<String?> readSecret(String k) => _storage.read(key: k);
  static Future<void> deleteSecret(String k) => _storage.delete(key: k);
}
