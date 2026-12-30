import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mindgraph/features/profile/application/manage_profile.dart';
import 'package:mindgraph/features/profile/application/profile_failure.dart';
import 'package:mindgraph/features/profile/domain/account_changes.dart';
import 'package:mindgraph/features/profile/domain/profile.dart';
import 'package:mocktail/mocktail.dart';

import 'profile_fixtures.dart';

void main() {
  setUpAll(registerChanges);
  late MockProfileRepository repository;
  late ManageProfile useCases;
  late int invalidations;

  setUp(() {
    repository = loadedRepository();
    invalidations = 0;
    useCases = ManageProfile(repository, () async {
      invalidations++;
    });
  });

  test('load rejects settings from another account', () async {
    when(repository.getSettings).thenAnswer((_) async => AccountSettings(
      userId: 'other',
      language: 'en',
      timezone: 'UTC',
      createdAt: timestamp,
      updatedAt: timestamp,
    ));
    await expectLater(useCases.load(), throwsA(ProfileFailure.unavailable));
  });

  test('both PATCH responses must belong to the original account', () async {
    when(() => repository.updateProfile(any())).thenAnswer(
      (_) async => Profile(
        id: 'other',
        username: 'Grace',
        email: profile.email,
        createdAt: timestamp,
        updatedAt: timestamp,
      ),
    );
    when(() => repository.updateSettings(any())).thenAnswer(
      (_) async => AccountSettings(
        userId: 'other',
        language: 'fr',
        timezone: 'UTC',
        createdAt: timestamp,
        updatedAt: timestamp,
      ),
    );
    await expectLater(
      useCases.updateProfile(profile, 'Grace', profile.email),
      throwsA(ProfileFailure.unavailable),
    );
    await expectLater(
      useCases.updateSettings(settings, 'fr', 'UTC'),
      throwsA(ProfileFailure.unavailable),
    );
    expect(invalidations, 0);
  });

  test('edits send only changed fields and never invalidate the session', () async {
    when(() => repository.updateProfile(any())).thenAnswer((_) async => profile);
    when(() => repository.updateSettings(any())).thenAnswer((_) async => settings);
    await useCases.updateProfile(profile, ' Grace ', ' ADA@EXAMPLE.ORG ');
    await useCases.updateSettings(settings, ' en ', ' Europe/Paris ');
    final edit = verify(() => repository.updateProfile(captureAny())).captured.single as ProfileChanges;
    final preferences = verify(() => repository.updateSettings(captureAny())).captured.single as SettingsChanges;
    expect(edit.username, 'Grace');
    expect(edit.email, isNull);
    expect(preferences.language, isNull);
    expect(preferences.timezone, 'Europe/Paris');
    expect(invalidations, 0);
  });

  test('email and language edits omit unchanged username and timezone', () async {
    when(() => repository.updateProfile(any())).thenAnswer((_) async => profile);
    when(() => repository.updateSettings(any())).thenAnswer((_) async => settings);

    await useCases.updateProfile(profile, ' Ada ', ' NEW@EXAMPLE.ORG ');
    await useCases.updateSettings(settings, ' zh-Hant-TW ', ' UTC ');

    final edit = verify(() => repository.updateProfile(captureAny()))
        .captured.single as ProfileChanges;
    final preferences = verify(() => repository.updateSettings(captureAny()))
        .captured.single as SettingsChanges;
    expect(edit.username, isNull);
    expect(edit.email, 'new@example.org');
    expect(preferences.language, 'zh-Hant-TW');
    expect(preferences.timezone, isNull);
    expect(invalidations, 0);
  });

  test('invalid mutations never reach the repository', () async {
    await expectLater(
      useCases.updateProfile(profile, ' Ada ', ' ADA@EXAMPLE.ORG '),
      throwsA(InvalidChange.empty),
    );
    await expectLater(
      useCases.updateSettings(settings, ' en ', ' UTC '),
      throwsA(InvalidChange.empty),
    );
    await expectLater(useCases.updateSettings(settings, 'en', 'Local'), throwsA(InvalidChange.timezone));
    await expectLater(useCases.changePassword('old', 'short'), throwsA(InvalidChange.newPassword));
    await expectLater(
      useCases.changePassword('😀' * 19, 'password'),
      throwsA(InvalidChange.currentPassword),
    );
    verifyNever(() => repository.updateProfile(any()));
    verifyNever(() => repository.updateSettings(any()));
    verifyNever(() => repository.changePassword(any()));
    expect(invalidations, 0);
  });

  test('a failed password request propagates without invalidation', () async {
    when(() => repository.changePassword(any())).thenAnswer(
      (_) async => throw ProfileFailure.wrongPassword,
    );
    await expectLater(
      useCases.changePassword('wrong', 'new password'),
      throwsA(ProfileFailure.wrongPassword),
    );
    verify(() => repository.changePassword(any())).called(1);
    expect(invalidations, 0);
  });

  test('password change waits for remote success and local cleanup', () async {
    final remote = Completer<void>();
    final local = Completer<void>();
    when(() => repository.changePassword(any())).thenAnswer((_) => remote.future);
    useCases = ManageProfile(repository, () {
      invalidations++;
      return local.future;
    });
    var finished = false;
    final changing = useCases.changePassword('old', ' new pass ').then((_) {
      finished = true;
    });
    expect(invalidations, 0);
    remote.complete();
    await Future<void>.delayed(Duration.zero);
    expect(invalidations, 1);
    expect(finished, isFalse);
    local.complete();
    await changing;
    final change = verify(() => repository.changePassword(captureAny())).captured.single as PasswordChange;
    expect(change.current, 'old');
    expect(change.next, ' new pass ');
  });

  test('only a successful deletion invalidates the session', () async {
    when(repository.deleteAccount).thenThrow(ProfileFailure.unavailable);
    await expectLater(useCases.deleteAccount(), throwsA(ProfileFailure.unavailable));
    expect(invalidations, 0);
    when(repository.deleteAccount).thenAnswer((_) async {});
    await useCases.deleteAccount();
    expect(invalidations, 1);
  });
}
