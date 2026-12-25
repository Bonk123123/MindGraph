final class SessionTokens {
  SessionTokens({
    required this.accessToken,
    required this.refreshToken,
    required this.accessExpiresAt,
  }) {
    if (!_isToken(accessToken) || !_isToken(refreshToken)) {
      throw const FormatException('Invalid session token');
    }
  }

  final String accessToken;
  final String refreshToken;
  final DateTime accessExpiresAt;

  bool isExpired(DateTime now) => !accessExpiresAt.isAfter(now);

  static bool _isToken(String value) =>
      value.isNotEmpty && !RegExp(r'[^!-~]').hasMatch(value);
}
