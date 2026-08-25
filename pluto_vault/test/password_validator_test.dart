import 'package:flutter_test/flutter_test.dart';

import 'package:pluto_vault/core/security/password_validator.dart';

void main() {
  group('PasswordValidator', () {
    test('accepts password with 8 or more characters', () {
      expect(
        PasswordValidator.isValid('12345678'),
        isTrue,
      );
    });

    test('rejects password shorter than 8 characters', () {
      expect(
        PasswordValidator.isValid('1234567'),
        isFalse,
      );
    });

    test('rejects empty password', () {
      expect(
        PasswordValidator.isValid(''),
        isFalse,
      );
    });
  });
}