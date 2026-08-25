class PasswordValidator {
  static const int minimumLength = 8;

  static bool isValid(String password) {
    return password.length >= minimumLength;
  }
}