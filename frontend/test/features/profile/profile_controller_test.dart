import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mindgraph/app/di/identity_providers.dart';
import 'package:mindgraph/app/di/profile_providers.dart';
import 'package:mindgraph/features/identity/domain/session_tokens.dart';
import 'package:mindgraph/features/profile/application/manage_profile.dart';
import 'package:mindgraph/features/profile/application/profile_failure.dart';
import 'package:mindgraph/features/profile/domain/account_changes.dart';
import 'package:mindgraph/features/profile/domain/profile.dart';
import 'package:mindgraph/features/profile/presentation/profile_controller.dart';
import 'package:mocktail/mocktail.dart';

import '../identity/fakes.dart';
import 'profile_fixtures.dart';

void main() {
  setUpAll(registerChanges);
  group('controller', () {
    late MockProfileRepository repository;
    late ProfileController controller;
    late int invalidations;

    setUp(() async {
      repository = loadedRepository();
      invalidations = 0;
      controller = ProfileController(ManageProfile(repository, () async {
        invalidations++;
      }));
      addTearDown(controller.dispose);
      await Future<void>.delayed(Duration.zero);
      expect(controller.state.account.requireValue, (profile: profile, settings: settings));
    });

    test('validation and email conflict preserve the account until a successful edit', () async {
      await controller.updateProfile('', profile.email);
      expect(controller.state.invalid, InvalidChange.username);
      verifyNever(() => repository.updateProfile(any()));

      when(() => repository.updateProfile(any())).thenThrow(ProfileFailure.emailTaken);
      await controller.updateProfile('Ada', 'taken@example.org');
      expect(controller.state.failure, ProfileFailure.emailTaken);
      expect(controller.state.account.requireValue!.profile, same(profile));
      expect(controller.state.submitting, isFalse);

      final updated = Profile(
        id: profile.id,
        username: 'Grace',
        email: profile.email,
        createdAt: timestamp,
        updatedAt: timestamp,
      );
      when(() => repository.updateProfile(any())).thenAnswer((_) async => updated);
      await controller.updateProfile('Grace', profile.email);
      expect(controller.state.account.requireValue, (profile: updated, settings: settings));
      expect(controller.state.failure, isNull);
      expect(controller.state.invalid, isNull);
      expect(invalidations, 0);
    });

    test('settings failure preserves edits for retry and success uses the server value', () async {
      when(() => repository.updateSettings(any())).thenThrow(ProfileFailure.invalidInput);
      await controller.updateSettings('fr', 'Europe/Unknown');
      expect(controller.state.failure, ProfileFailure.invalidInput);
      expect(controller.state.account.requireValue!.settings, same(settings));

      final updated = AccountSettings(
        userId: profile.id,
        language: 'fr-FR',
        timezone: 'UTC',
        createdAt: timestamp,
        updatedAt: timestamp,
      );
      when(() => repository.updateSettings(any())).thenAnswer((_) async => updated);
      await controller.updateSettings('fr-fr', 'UTC');
      expect(controller.state.account.requireValue, (profile: profile, settings: updated));
      expect(controller.state.failure, isNull);
      expect(invalidations, 0);
    });

    test('password failures allow retry and only success clears the account', () async {
      await controller.changePassword('old', '😀' * 19);
      expect(controller.state.invalid, InvalidChange.newPassword);
      verifyNever(() => repository.changePassword(any()));
      for (final failure in [
        ProfileFailure.wrongPassword,
        ProfileFailure.passwordChanged,
        ProfileFailure.unavailable,
      ]) {
        when(() => repository.changePassword(any())).thenThrow(failure);
        await controller.changePassword('old', 'password');
        expect(controller.state.failure, failure);
        expect(controller.state.action, AccountAction.password);
        expect(controller.state.submitting, isFalse);
        expect(controller.state.invalid, isNull);
        expect(controller.state.account.requireValue!.profile, same(profile));
        expect(invalidations, 0);
      }
      when(() => repository.changePassword(any())).thenAnswer((_) async {});
      await controller.changePassword('old', 'password');
      expect(controller.state.failure, isNull);
      expect(controller.state.account.requireValue, isNull);
      expect(invalidations, 1);
    });

    test('a pending password change blocks other writes through cleanup', () async {
      final cleanup = Completer<void>();
      var cleanupCalls = 0;
      final changing = ProfileController(
        ManageProfile(repository, () {
          cleanupCalls++;
          return cleanup.future;
        }),
      );
      addTearDown(changing.dispose);
      await Future<void>.delayed(Duration.zero);
      when(() => repository.changePassword(any())).thenAnswer((_) async {});

      final pending = changing.changePassword('old', 'new password');
      await Future<void>.delayed(Duration.zero);
      expect(cleanupCalls, 1);
      expect(changing.state.submitting, isTrue);
      expect(changing.state.action, AccountAction.password);
      await changing.updateProfile('Grace', profile.email);
      await changing.updateSettings('fr', 'UTC');
      await changing.deleteAccount();
      verifyNever(() => repository.updateProfile(any()));
      verifyNever(() => repository.updateSettings(any()));
      verifyNever(repository.deleteAccount);

      cleanup.completeError(ProfileFailure.sessionCleanup);
      await pending;
      expect(changing.state.submitting, isFalse);
      expect(changing.state.failure, ProfileFailure.sessionCleanup);
      expect(changing.state.account.requireValue, isNull);
      await changing.changePassword('old', 'new password');
      verify(() => repository.changePassword(any())).called(1);
      expect(cleanupCalls, 1);
    });

    test('a cleanup failure after deletion cannot trigger another remote write', () async {
      when(repository.deleteAccount).thenAnswer((_) async {});
      final failing = ProfileController(ManageProfile(repository, () async {
        throw ProfileFailure.sessionCleanup;
      }));
      addTearDown(failing.dispose);
      await Future<void>.delayed(Duration.zero);
      await failing.deleteAccount();
      expect(failing.state.failure, ProfileFailure.sessionCleanup);
      expect(failing.state.account.requireValue, isNull);
      await failing.deleteAccount();
      verify(repository.deleteAccount).called(1);
    });

    test('deletion blocks concurrent writes, allows retry and cannot repeat after success', () async {
      final pending = Completer<void>();
      when(repository.deleteAccount).thenAnswer((_) => pending.future);
      final deleting = controller.deleteAccount();
      expect(controller.state.submitting, isTrue);
      await controller.deleteAccount();
      await controller.changePassword('old', 'password');
      verifyNever(() => repository.changePassword(any()));
      verify(repository.deleteAccount).called(1);
      expect(invalidations, 0);
      pending.completeError(ProfileFailure.unavailable);
      await deleting;
      expect(controller.state.failure, ProfileFailure.unavailable);
      expect(controller.state.account.requireValue!.profile, same(profile));
      expect(invalidations, 0);

      when(repository.deleteAccount).thenAnswer((_) async {});
      await controller.deleteAccount();
      await controller.deleteAccount();
      verify(repository.deleteAccount).called(1);
      expect(controller.state.account.requireValue, isNull);
      expect(invalidations, 1);
    });
  });

  group('session integration', () {
    late ProviderContainer container;
    late MemorySessionStore store;
    late MockProfileRepository repository;
    late FakeIdentityRepository identity;
    late ProviderSubscription<ProfileState> subscription;

    setUp(() async {
      store = MemorySessionStore(_tokens('first'));
      repository = loadedRepository();
      identity = FakeIdentityRepository()..onSignIn = (_) async => _tokens('next');
      container = ProviderContainer(overrides: [
        identityRepositoryProvider.overrideWithValue(identity),
        sessionStoreProvider.overrideWithValue(store),
        profileRepositoryProvider.overrideWith((ref) => repository),
      ]);
      addTearDown(container.dispose);
      await container.read(sessionControllerProvider.notifier).restored;
      subscription = container.listen(profileControllerProvider, (_, _) {});
      await Future<void>.delayed(Duration.zero);
      expect(subscription.read().account.requireValue!.profile, same(profile));
    });

    test('leaving the page during a password change still clears local credentials', () async {
      final pending = Completer<void>();
      when(() => repository.changePassword(any())).thenAnswer((_) => pending.future);
      final changing = container.read(profileControllerProvider.notifier)
          .changePassword('old', 'password');
      subscription.close();
      await container.pump();
      pending.complete();
      await changing;
      expect(store.saved, isNull);
      expect(container.read(sessionControllerProvider).status, SessionStatus.signedOut);
      expect(identity.revoked, isEmpty);
    });

    test('a listener that stays mounted after sign-out makes no new requests', () async {
      when(repository.deleteAccount).thenAnswer((_) async {});
      await container.read(profileControllerProvider.notifier).deleteAccount();
      await container.pump();
      expect(subscription.read().account.requireValue, isNull);
      verify(repository.getProfile).called(1);
      verify(repository.getSettings).called(1);
    });

    test('a late password change preserves the replacement account', () async {
      final pending = Completer<void>();
      when(() => repository.changePassword(any()))
          .thenAnswer((_) => pending.future);
      final changing = container
          .read(profileControllerProvider.notifier)
          .changePassword('old', 'password');

      final replacement = Profile(
        id: 'next',
        username: 'Grace',
        email: 'new@example.org',
        createdAt: timestamp,
        updatedAt: timestamp,
      );
      final preferences = AccountSettings(
        userId: replacement.id,
        language: 'fr',
        timezone: 'Europe/Paris',
        createdAt: timestamp,
        updatedAt: timestamp,
      );
      when(repository.getProfile).thenAnswer((_) async => replacement);
      when(repository.getSettings).thenAnswer((_) async => preferences);
      await container
          .read(sessionControllerProvider.notifier)
          .signIn('new@example.org', 'password');
      await container.pump();
      pending.complete();
      await changing;
      await container.pump();

      expect(store.saved!.accessToken, 'access-next');
      expect(
        container.read(sessionControllerProvider).status,
        SessionStatus.signedIn,
      );
      expect(
        subscription.read().account.requireValue,
        (profile: replacement, settings: preferences),
      );
      expect(subscription.read().submitting, isFalse);
      verify(() => repository.changePassword(any())).called(1);
    });

    test('a late deletion cannot invalidate a replacement session', () async {
      final pending = Completer<void>();
      when(repository.deleteAccount).thenAnswer((_) => pending.future);
      final deleting = container.read(profileControllerProvider.notifier).deleteAccount();
      await container.read(sessionControllerProvider.notifier)
          .signIn('new@example.org', 'password');
      pending.complete();
      await deleting;
      expect(store.saved!.accessToken, 'access-next');
      expect(container.read(sessionControllerProvider).status, SessionStatus.signedIn);
    });
  });
}

SessionTokens _tokens(String name) => SessionTokens(
  accessToken: 'access-$name',
  refreshToken: 'refresh-$name',
  accessExpiresAt: DateTime.now().add(const Duration(hours: 1)),
);
