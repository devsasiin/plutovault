import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('AES-256-GCM package is available', () {
    final algorithm = AesGcm.with256bits();

    expect(algorithm, isNotNull);
  });

  test('Argon2id package is available', () {
    final algorithm = Argon2id(
      memory: 10 * 1000,
      parallelism: 2,
      iterations: 1,
      hashLength: 32,
    );

    expect(algorithm, isNotNull);
  });
}