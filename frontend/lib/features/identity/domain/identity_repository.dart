import 'credentials.dart';
import 'session_tokens.dart';

abstract interface class IdentityRepository {
  Future<SessionTokens> register(RegistrationCredentials credentials);
  Future<SessionTokens> signIn(SignInCredentials credentials);
  Future<SessionTokens> refresh(String refreshToken);
  Future<void> signOut(String refreshToken);
}

abstract interface class SessionStore {
  Future<SessionTokens?> read();
  Future<void> write(SessionTokens tokens);
  Future<void> clear();
}
