import 'dart:convert';

enum InvalidCredential implements Exception { username, email, password }

final class SignInCredentials {
  factory SignInCredentials(String email, String password) {
    final normalized = email.trim().toLowerCase();
    if (normalized.isEmpty ||
        utf8.encode(normalized).length > 254 ||
        normalized.contains('\u0000')) {
      throw InvalidCredential.email;
    }
    if (password.isEmpty || utf8.encode(password).length > 72) {
      throw InvalidCredential.password;
    }
    return SignInCredentials._(normalized, password);
  }

  const SignInCredentials._(this.email, this.password);

  final String email;
  final String password;
}

final class RegistrationCredentials {
  factory RegistrationCredentials(
    String username,
    String email,
    String password,
  ) {
    final name = username.trim();
    if (name.isEmpty || name.runes.length > 80 || name.contains('\u0000')) {
      throw InvalidCredential.username;
    }
    final signIn = SignInCredentials(email, password);
    final address = signIn.email;
    final at = address.lastIndexOf('@');
    // The backend owns full mailbox parsing.
    if (at <= 0 ||
        at == address.length - 1 ||
        address.indexOf('@') != at ||
        RegExp(r'[\s\x00-\x1f\x7f]').hasMatch(address)) {
      throw InvalidCredential.email;
    }
    if (password.runes.length < 8) throw InvalidCredential.password;
    return RegistrationCredentials._(name, signIn);
  }

  const RegistrationCredentials._(this.username, this.signIn);

  final String username;
  final SignInCredentials signIn;
}
