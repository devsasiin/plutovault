import 'package:flutter_test/flutter_test.dart';
import 'package:pluto_vault/core/security/password_validator.dart';

void main() {
  test('accepts a long passphrase without trimming it', () {
    expect(PasswordValidator.isValid(' a test passphrase '), isTrue);
    expect(PasswordValidator.isValid('🪐' * 15), isTrue);
  });

  test(
    'rejects empty, whitespace-only, short and excessively long passwords',
    () {
      for (final password in ['', ' ' * 15, 'a' * 14, 'a' * 129, '🪐' * 14]) {
        expect(PasswordValidator.isValid(password), isFalse);
      }
    },
  );
}
