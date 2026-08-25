import 'dart:typed_data';

import 'package:encrypt/encrypt.dart';

class VaultEncryptionResult {
  final String encryptedData;
  final String iv;

  const VaultEncryptionResult({
    required this.encryptedData,
    required this.iv,
  });
}

class VaultEncryptionService {
  VaultEncryptionResult encrypt({
    required String plainText,
    required Uint8List keyBytes,
  }) {
    final key = Key(keyBytes);

    final iv = IV.fromSecureRandom(16);

    final encrypter = Encrypter(
      AES(
        key,
        mode: AESMode.cbc,
      ),
    );

    final encrypted = encrypter.encrypt(
      plainText,
      iv: iv,
    );

    return VaultEncryptionResult(
      encryptedData: encrypted.base64,
      iv: iv.base64,
    );
  }

  String decrypt({
    required String encryptedData,
    required String iv,
    required Uint8List keyBytes,
  }) {
    final key = Key(keyBytes);

    final encryptionIv = IV.fromBase64(iv);

    final encrypter = Encrypter(
      AES(
        key,
        mode: AESMode.cbc,
      ),
    );

    return encrypter.decrypt64(
      encryptedData,
      iv: encryptionIv,
    );
  }
}