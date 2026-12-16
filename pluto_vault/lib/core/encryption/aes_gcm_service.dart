import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

class VaultEncryptionResult {
  final String cipherText;
  final String nonce;
  final String mac;

  const VaultEncryptionResult({
    required this.cipherText,
    required this.nonce,
    required this.mac,
  });
}

class AesGcmService {
  final AesGcm _algorithm = AesGcm.with256bits();

  Future<VaultEncryptionResult> encrypt({
    required String plainText,
    required Uint8List keyBytes,
    List<int> aad = const [],
  }) async {
    final secretKey = SecretKey(keyBytes);

    final secretBox = await _algorithm.encrypt(
      utf8.encode(plainText),
      secretKey: secretKey,
      aad: aad,
    );

    return VaultEncryptionResult(
      cipherText: base64Encode(secretBox.cipherText),
      nonce: base64Encode(secretBox.nonce),
      mac: base64Encode(secretBox.mac.bytes),
    );
  }

  Future<String> decrypt({
    required String cipherText,
    required String nonce,
    required String mac,
    required Uint8List keyBytes,
    List<int> aad = const [],
  }) async {
    final secretKey = SecretKey(keyBytes);

    final secretBox = SecretBox(
      base64Decode(cipherText),
      nonce: base64Decode(nonce),
      mac: Mac(base64Decode(mac)),
    );

    final decrypted = await _algorithm.decrypt(
      secretBox,
      secretKey: secretKey,
      aad: aad,
    );

    return utf8.decode(decrypted);
  }
}
