import '../../../core/errors/failure.dart';
import '../../../core/network/dio_client.dart';
import '../application/identity_failure.dart';
import '../domain/credentials.dart';
import '../domain/identity_repository.dart';
import '../domain/session_tokens.dart';

final class AuthDataSource {
  const AuthDataSource(this._client);

  final DioClient _client;

  Future<Object?> post(String path, Map<String, Object?> body) =>
      _client.request(HttpMethod.post, path, body: body);
}

final class RemoteIdentityRepository implements IdentityRepository {
  RemoteIdentityRepository(this._source, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final AuthDataSource _source;
  final DateTime Function() _now;

  @override
  Future<SessionTokens> register(RegistrationCredentials credentials) =>
      _tokens('/auth/register', {
        'username': credentials.username,
        'email': credentials.signIn.email,
        'password': credentials.signIn.password,
      });

  @override
  Future<SessionTokens> signIn(SignInCredentials credentials) =>
      _tokens('/auth/login', {
        'email': credentials.email,
        'password': credentials.password,
      });

  @override
  Future<SessionTokens> refresh(String refreshToken) =>
      _tokens('/auth/refresh', {'refresh_token': refreshToken});

  @override
  Future<void> signOut(String refreshToken) async {
    await _post('/auth/logout', {'refresh_token': refreshToken});
  }

  Future<SessionTokens> _tokens(
    String path,
    Map<String, Object?> body,
  ) async {
    final response = await _post(path, body);
    try {
      return _TokenResponse.fromJson(response).toDomain(_now());
    } on FormatException {
      throw IdentityFailure.unexpectedResponse;
    }
  }

  Future<Object?> _post(String path, Map<String, Object?> body) async {
    try {
      return await _source.post(path, body);
    } on Failure catch (failure) {
      throw switch (failure) {
        Failure.unauthorized when path == '/auth/login' =>
          IdentityFailure.invalidCredentials,
        Failure.unauthorized => IdentityFailure.sessionExpired,
        Failure.conflict when path == '/auth/register' =>
          IdentityFailure.duplicateEmail,
        Failure.invalidRequest => IdentityFailure.invalidRequest,
        Failure.unexpectedResponse => IdentityFailure.unexpectedResponse,
        _ => IdentityFailure.serviceUnavailable,
      };
    }
  }
}

final class _TokenResponse {
  const _TokenResponse(this.accessToken, this.refreshToken, this.expiresIn);

  factory _TokenResponse.fromJson(Object? json) => switch (json) {
    {
      'access_token': final String access,
      'refresh_token': final String refresh,
      'token_type': 'Bearer',
      'expires_in': final int seconds,
    } when seconds > 0 && seconds <= 8640000000000 =>
      _TokenResponse(access, refresh, seconds),
    _ => throw const FormatException('Invalid token response'),
  };

  final String accessToken;
  final String refreshToken;
  final int expiresIn;

  SessionTokens toDomain(DateTime now) {
    final expiry = now.millisecondsSinceEpoch + expiresIn * 1000;
    if (expiry > 8640000000000000) {
      throw const FormatException('Invalid token expiration');
    }
    return SessionTokens(
      accessToken: accessToken,
      refreshToken: refreshToken,
      accessExpiresAt: DateTime.fromMillisecondsSinceEpoch(expiry, isUtc: true),
    );
  }
}
