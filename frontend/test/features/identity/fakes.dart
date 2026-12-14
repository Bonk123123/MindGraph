import 'package:mindgraph/features/identity/domain/credentials.dart';
import 'package:mindgraph/features/identity/domain/identity_repository.dart';
import 'package:mindgraph/features/identity/domain/session_tokens.dart';

final now = DateTime.utc(2026, 12, 14);

SessionTokens pair(String name, {bool expired = false}) => SessionTokens(
  accessToken: 'access-$name',
  refreshToken: 'refresh-$name',
  accessExpiresAt: now.add(Duration(minutes: expired ? -1 : 1)),
);

final class MemorySessionStore implements SessionStore {
  MemorySessionStore([this.saved]);

  SessionTokens? saved;
  Future<SessionTokens?> Function()? onRead;
  Future<void> Function(SessionTokens)? onWrite;
  Future<void> Function()? onClear;
  final writes = <SessionTokens>[];

  @override
  Future<SessionTokens?> read() async {
    final read = onRead;
    if (read != null) return read();
    return saved;
  }

  @override
  Future<void> write(SessionTokens tokens) async {
    await onWrite?.call(tokens);
    writes.add(tokens);
    saved = tokens;
  }

  @override
  Future<void> clear() async {
    await onClear?.call();
    saved = null;
  }
}

final class FakeIdentityRepository implements IdentityRepository {
  Future<SessionTokens> Function(RegistrationCredentials)? onRegister;
  Future<SessionTokens> Function(SignInCredentials)? onSignIn;
  Future<SessionTokens> Function(String)? onRefresh;
  Future<void> Function(String)? onSignOut;
  final refreshed = <String>[];
  final revoked = <String>[];

  @override
  Future<SessionTokens> register(RegistrationCredentials credentials) async =>
      onRegister!(credentials);

  @override
  Future<SessionTokens> signIn(SignInCredentials credentials) async =>
      onSignIn!(credentials);

  @override
  Future<SessionTokens> refresh(String refreshToken) async {
    refreshed.add(refreshToken);
    return onRefresh!(refreshToken);
  }

  @override
  Future<void> signOut(String refreshToken) async {
    revoked.add(refreshToken);
    await onSignOut?.call(refreshToken);
  }
}
