import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../features/identity/application/identity_session.dart';
import '../../features/identity/domain/identity_repository.dart';
import '../../features/identity/infrastructure/authenticated_dio_client.dart';
import '../../features/identity/infrastructure/remote_identity_repository.dart';
import '../../features/identity/infrastructure/secure_session_store.dart';
import '../../features/identity/presentation/session_controller.dart';
import 'core_providers.dart';

export '../../features/identity/application/identity_failure.dart';
export '../../features/identity/application/identity_session.dart'
    show SessionState, SessionStatus;

// Recreated coordinators share the same store and persistence queue. On web,
// the record survives reloads in the current tab.
const _platformSessionStore = SecureSessionStore(
  FlutterSecureStorage(
    // The macOS runner uses its login Keychain without Keychain Sharing.
    mOptions: MacOsOptions(usesDataProtectionKeychain: false),
    webOptions: WebOptions(useSessionStorage: true),
  ),
);

final sessionStoreProvider = Provider<SessionStore>(
  (ref) => _platformSessionStore,
);

final identityRepositoryProvider = Provider<IdentityRepository>(
  (ref) => RemoteIdentityRepository(AuthDataSource(ref.watch(dioProvider))),
);

final _identitySessionProvider = Provider<IdentitySession>((ref) {
  final session = IdentitySession(
    ref.watch(identityRepositoryProvider),
    ref.watch(sessionStoreProvider),
  );
  ref.onDispose(session.dispose);
  return session;
});

final sessionControllerProvider =
    StateNotifierProvider<SessionController, SessionState>(
      (ref) => SessionController(ref.watch(_identitySessionProvider)),
    );

final authenticatedDioProvider = Provider<AuthenticatedDioClient>((ref) {
  final client = AuthenticatedDioClient(
    baseUrl: ref.watch(apiBaseUrlProvider),
    session: ref.watch(_identitySessionProvider),
  );
  ref.onDispose(client.close);
  return client;
});
