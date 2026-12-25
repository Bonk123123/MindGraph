import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mindgraph/app/di/identity_providers.dart';
import 'package:mindgraph/features/identity/application/identity_session.dart';
import 'package:mindgraph/features/identity/domain/credentials.dart';
import 'package:mindgraph/features/identity/domain/session_tokens.dart';

import 'fakes.dart';

void main() {
  test('registration measures username and password limits like the API', () {
    final credentials = RegistrationCredentials(
      '  Example  ',
      ' Example@Email.test ',
      '  abcdef',
    );
    expect(credentials.username, 'Example');
    expect(credentials.signIn.email, 'example@email.test');
    expect(credentials.signIn.password, '  abcdef');
    expect(
      () => RegistrationCredentials('Example', 'invalid', 'password'),
      throwsA(InvalidCredential.email),
    );
    expect(
      () => RegistrationCredentials('Example', 'a@b.test', 'short'),
      throwsA(InvalidCredential.password),
    );
    expect(SignInCredentials('a@b.test', 'short').password, 'short');
    expect(
      () => SignInCredentials('a@b.test', List.filled(19, '😀').join()),
      throwsA(InvalidCredential.password),
    );
  });

  test('routes observe startup, sign-in and local session invalidation', () async {
    final store = MemorySessionStore();
    final pending = Completer<SessionTokens>();
    final repository = FakeIdentityRepository()..onSignIn = (_) => pending.future;
    final container = ProviderContainer(
      overrides: [
        sessionStoreProvider.overrideWithValue(store),
        identityRepositoryProvider.overrideWithValue(repository),
      ],
    );
    addTearDown(container.dispose);
    final states = <SessionStatus>[];
    container.listen(
      sessionControllerProvider,
      (_, state) => states.add(state.status),
      fireImmediately: true,
    );
    final controller = container.read(sessionControllerProvider.notifier);
    await controller.restored;
    await expectLater(
      controller.signIn('', 'password'),
      throwsA(IdentityFailure.invalidEmail),
    );
    final signIn = controller.signIn('a@b.test', 'password');
    pending.complete(pair('signed-in'));
    await signIn;
    await controller.invalidateLocalSession();

    expect(states, [
      SessionStatus.restoring,
      SessionStatus.signedOut,
      SessionStatus.authenticating,
      SessionStatus.signedIn,
      SessionStatus.signedOut,
    ]);
    expect(store.saved, isNull);
    expect(repository.revoked, isEmpty);
  });

  test('restoring an expired access token persists a rotated pair', () async {
    final original = pair('expired', expired: true);
    final rotated = pair('rotated');
    final store = MemorySessionStore(original);
    final repository = FakeIdentityRepository()..onRefresh = (_) async => rotated;
    final session = IdentitySession(repository, store, now: () => now);
    addTearDown(session.dispose);

    await session.restored;

    expect(repository.refreshed, [original.refreshToken]);
    expect(store.writes, [rotated]);
    expect((await session.access()).tokens, same(rotated));
    expect(session.state.status, SessionStatus.signedIn);
  });

  test('registration can be retried after a duplicate email', () async {
    final registered = pair('registered');
    final store = MemorySessionStore();
    final repository = FakeIdentityRepository()
      ..onRegister = (_) async => throw IdentityFailure.duplicateEmail;
    final container = ProviderContainer(
      overrides: [
        sessionStoreProvider.overrideWithValue(store),
        identityRepositoryProvider.overrideWithValue(repository),
      ],
    );
    addTearDown(container.dispose);
    final failures = <IdentityFailure?>[];
    container.listen(
      sessionControllerProvider,
      (_, state) => failures.add(state.failure),
    );
    final controller = container.read(sessionControllerProvider.notifier);
    await controller.restored;

    await expectLater(
      controller.register('Example', 'a@example.test', 'password'),
      throwsA(IdentityFailure.duplicateEmail),
    );
    final rejected = container.read(sessionControllerProvider);
    expect(rejected.status, SessionStatus.signedOut);
    expect(rejected.failure, IdentityFailure.duplicateEmail);
    expect(store.saved, isNull);

    repository.onRegister = (credentials) async {
      expect(credentials.username, 'Example');
      expect(credentials.signIn.email, 'a@example.test');
      return registered;
    };
    await controller.register(' Example ', ' A@Example.test ', 'password');

    final accepted = container.read(sessionControllerProvider);
    expect(accepted.status, SessionStatus.signedIn);
    expect(accepted.failure, isNull);
    expect(failures, contains(IdentityFailure.duplicateEmail));
    expect(store.writes, [registered]);
  });

  test('a failed rotation write clears a partially persisted pair', () async {
    final rotated = pair('rotated');
    final store = MemorySessionStore(pair('old'));
    store.onWrite = (tokens) async {
      store.saved = tokens;
      throw IdentityFailure.storageUnavailable;
    };
    final repository = FakeIdentityRepository()
      ..onRefresh = (_) async => rotated;
    final session = IdentitySession(repository, store, now: () => now);
    addTearDown(session.dispose);
    await session.restored;

    await expectLater(
      session.refresh(),
      throwsA(IdentityFailure.storageUnavailable),
    );

    expect(session.state.status, SessionStatus.signedOut);
    expect(session.state.failure, IdentityFailure.storageUnavailable);
    expect(store.saved, isNull);
    expect(repository.revoked, [rotated.refreshToken]);
    await expectLater(session.access(), throwsA(IdentityFailure.sessionExpired));
  });

  test('a rejected refresh clears the stored and observable session', () async {
    final store = MemorySessionStore(pair('old', expired: true));
    final repository = FakeIdentityRepository()
      ..onRefresh = (_) async => throw IdentityFailure.sessionExpired;
    final session = IdentitySession(repository, store, now: () => now);
    addTearDown(session.dispose);

    await session.restored;

    expect(session.state.status, SessionStatus.signedOut);
    expect(session.state.failure, IdentityFailure.sessionExpired);
    expect(store.saved, isNull);
    await expectLater(session.access(), throwsA(IdentityFailure.sessionExpired));
  });

  test('failed remote sign-out still clears the local session', () async {
    final original = pair('old');
    final store = MemorySessionStore(original);
    final repository = FakeIdentityRepository()
      ..onSignOut = (_) async => throw IdentityFailure.serviceUnavailable;
    final session = IdentitySession(repository, store, now: () => now);
    addTearDown(session.dispose);

    await session.restored;
    await expectLater(
      session.signOut(),
      throwsA(IdentityFailure.serviceUnavailable),
    );

    expect(repository.revoked, [original.refreshToken]);
    expect(store.saved, isNull);
    expect(session.state.status, SessionStatus.signedOut);
  });

  test('sign-out during startup revokes the stored session after it is read', () async {
    final reading = Completer<void>();
    final readResult = Completer<SessionTokens?>();
    final saved = pair('stored');
    final store = MemorySessionStore(saved)
      ..onRead = () {
        reading.complete();
        return readResult.future;
      };
    final repository = FakeIdentityRepository();
    final session = IdentitySession(repository, store, now: () => now);
    addTearDown(session.dispose);
    await reading.future;

    final signOut = session.signOut();
    expect(session.state.status, SessionStatus.signedOut);
    readResult.complete(saved);
    await Future.wait([session.restored, signOut]);

    expect(repository.revoked, [saved.refreshToken]);
    expect(store.saved, isNull);
    expect(session.state.status, SessionStatus.signedOut);
  });

  test('a late sign-in cannot overwrite a newer sign-in', () async {
    final entered = Completer<void>();
    final first = Completer<SessionTokens>();
    final older = pair('older');
    final newer = pair('newer');
    final repository = FakeIdentityRepository()
      ..onSignIn = (credentials) {
        if (credentials.email == 'first@example.test') {
          entered.complete();
          return first.future;
        }
        return Future.value(newer);
      };
    final store = MemorySessionStore();
    final session = IdentitySession(repository, store, now: () => now);
    addTearDown(session.dispose);
    await session.restored;

    final stale = expectLater(
      session.signIn('first@example.test', 'password'),
      throwsA(IdentityFailure.superseded),
    );
    await entered.future;
    await session.signIn('second@example.test', 'password');
    first.complete(older);
    await stale;

    expect(store.writes, [newer]);
    expect(repository.revoked, contains(older.refreshToken));
    expect((await session.access()).tokens, same(newer));
  });

  test('guarded invalidation cannot clear a replacement session', () async {
    final original = pair('old');
    final newer = pair('new');
    final store = MemorySessionStore(original);
    final repository = FakeIdentityRepository()..onSignIn = (_) async => newer;
    final session = IdentitySession(repository, store, now: () => now);
    addTearDown(session.dispose);
    await session.restored;
    final originalId = session.state.sessionId!;

    await session.signIn('other@example.test', 'password');
    await session.invalidateLocalSession(sessionId: originalId);

    expect(store.saved, same(newer));
    expect(session.state.status, SessionStatus.signedIn);
  });

  test('invalidation clears a write already in progress', () async {
    final writing = Completer<void>();
    final finishWrite = Completer<void>();
    final original = pair('old');
    final store = MemorySessionStore(original)
      ..onWrite = (_) {
        writing.complete();
        return finishWrite.future;
      };
    final repository = FakeIdentityRepository()
      ..onRefresh = (_) async => pair('rotated');
    final session = IdentitySession(repository, store, now: () => now);
    addTearDown(session.dispose);
    await session.restored;

    final refreshing = expectLater(
      session.refresh(),
      throwsA(IdentityFailure.superseded),
    );
    await writing.future;
    final invalidation = session.invalidateLocalSession();
    expect(session.state.status, SessionStatus.signedOut);
    finishWrite.complete();
    await Future.wait([refreshing, invalidation]);

    expect(store.saved, isNull);
    expect(session.state.status, SessionStatus.signedOut);
  });

  test('a replacement coordinator waits for disposed storage writes', () async {
    final writing = Completer<void>();
    final finishWrite = Completer<void>();
    final store = MemorySessionStore(pair('old'))
      ..onWrite = (_) {
        writing.complete();
        return finishWrite.future;
      };
    final repository = FakeIdentityRepository()
      ..onRefresh = (_) async => pair('rotated');
    final original = IdentitySession(repository, store, now: () => now);
    await original.restored;
    final refreshing = expectLater(
      original.refresh(),
      throwsA(IdentityFailure.superseded),
    );
    await writing.future;
    original.dispose();
    final replacement = IdentitySession(repository, store, now: () => now);
    addTearDown(replacement.dispose);
    finishWrite.complete();
    await Future.wait([refreshing, replacement.restored]);

    expect(store.saved, isNull);
    expect(replacement.state.status, SessionStatus.signedOut);
  });
}
