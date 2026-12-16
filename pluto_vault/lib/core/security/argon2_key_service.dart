import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

class Argon2KeyService {
  static const int saltLength = 16;
  static const int keyLength = 32;
  static const int memory = 64 * 1000;
  static const int iterations = 3;
  static const int parallelism = 2;

  final Argon2id _argon2 = Argon2id(
    memory: memory,
    iterations: iterations,
    parallelism: parallelism,
    hashLength: keyLength,
  );

  Future<Uint8List> generateSalt() async {
    final random = Random.secure();

    return Uint8List.fromList(
      List<int>.generate(saltLength, (_) => random.nextInt(256)),
    );
  }

  Future<Uint8List> deriveKey({
    required String password,
    required Uint8List salt,
  }) async {
    final secretKey = await _argon2.deriveKey(
      secretKey: SecretKey(utf8.encode(password)),
      nonce: salt,
    );

    final bytes = await secretKey.extractBytes();

    return Uint8List.fromList(bytes);
  }

  String encodeSalt(Uint8List salt) {
    return base64Encode(salt);
  }

  Uint8List decodeSalt(String encodedSalt) {
    return Uint8List.fromList(base64Decode(encodedSalt));
  }
}
