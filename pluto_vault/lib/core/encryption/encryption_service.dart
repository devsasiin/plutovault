import 'package:encrypt/encrypt.dart';

/// TEST-ONLY encryption service.
///
/// This intentionally uses a fixed key/IV so the Phase 14 prototype can
/// verify AES encryption/decryption and file handling.
/// DO NOT ship this implementation to production.
class EncryptionService {
  static const String _keyText = 'PlutoVaultTestKey123456789012345';
  static final Key _key = Key.fromUtf8(_keyText);

  static final IV _iv = IV.fromUtf8('PlutoVaultIV1234');

  static final Encrypter _encrypter = Encrypter(AES(_key, mode: AESMode.cbc));

 String encrypt(String plainText) {
    final encrypted = _encrypter.encrypt(
      plainText,
      iv: _iv,
    );

    return encrypted.base64;
  }

  String decrypt(String encryptedText) {
    return _encrypter.decrypt64(
      encryptedText,
      iv: _iv,
    );
  }
}
