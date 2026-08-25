import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

class KeyDerivationService {
  static const int saltLength = 16;
  static const int keyLength = 32;

  Uint8List generateSalt() {
    final random = Random.secure();

    return Uint8List.fromList(
      List<int>.generate(
        saltLength,
        (_) => random.nextInt(256),
      ),
    );
  }

  Uint8List deriveKey({
    required String password,
    required Uint8List salt,
  }) {
    final passwordBytes = utf8.encode(password);

    final hmac = Hmac(
      sha256,
      passwordBytes,
    );

    var block = <int>[
      ...salt,
      0,
      0,
      0,
      1,
    ];

    final result = <int>[];
    var previous = <int>[];

    while (result.length < keyLength) {
      final input = <int>[
        ...previous,
        ...block,
      ];

      previous = hmac.convert(input).bytes;

      result.addAll(previous);

      block = previous;
    }

    return Uint8List.fromList(
      result.take(keyLength).toList(),
    );
  }

  String encodeSalt(Uint8List salt) {
    return base64Encode(salt);
  }

  Uint8List decodeSalt(String encodedSalt) {
    return Uint8List.fromList(
      base64Decode(encodedSalt),
    );
  }
}