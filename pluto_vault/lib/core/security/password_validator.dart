class PasswordValidator {
  static const int minimumLength = 15;
  static const int maximumLength = 128;

  static bool isValid(String password) {
    final length = password.runes.length;
    return length >= minimumLength &&
        length <= maximumLength &&
        password.trim().isNotEmpty;
  }
}
