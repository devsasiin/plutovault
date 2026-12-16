import 'dart:convert';

import 'package:encrypt/encrypt.dart';

/// Read-only decoder for the shipped Phase 14 CBC prototype. This publicly
/// known key and fixed IV must never be used to write a vault.
class LegacyCbcDecoder {
  static const String _keyText = 'PlutoVaultTestKey123456789012345';
  static final Key _key = Key.fromUtf8(_keyText);
  static final IV _iv = IV.fromUtf8('PlutoVaultIV1234');
  static final Encrypter _encrypter = Encrypter(AES(_key, mode: AESMode.cbc));

  String decrypt(String encryptedText) => utf8.decode(
    _encrypter.decryptBytes(Encrypted.fromBase64(encryptedText), iv: _iv),
  );
}
