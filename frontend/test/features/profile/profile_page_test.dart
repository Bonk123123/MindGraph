import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mindgraph/app/app.dart';
import 'package:mindgraph/app/di/identity_providers.dart';
import 'package:mindgraph/app/di/profile_providers.dart';
import 'package:mindgraph/features/identity/domain/session_tokens.dart';
import 'package:mindgraph/features/profile/application/profile_failure.dart';
import 'package:mindgraph/features/profile/domain/account_changes.dart';
import 'package:mindgraph/features/profile/domain/profile.dart';
import 'package:mindgraph/features/profile/presentation/profile_page.dart';
import 'package:mindgraph/l10n/app_localizations.dart';
import 'package:mocktail/mocktail.dart';

import '../identity/fakes.dart';
import 'profile_fixtures.dart';

void main() {
  setUpAll(registerChanges);

  Future<MemorySessionStore> mount(
    WidgetTester tester,
    MockProfileRepository repository,
    Widget child,
  ) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = MemorySessionStore(
      SessionTokens(
        accessToken: 'access',
        refreshToken: 'refresh',
        accessExpiresAt: DateTime.now().add(const Duration(hours: 1)),
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          identityRepositoryProvider.overrideWithValue(
            FakeIdentityRepository(),
          ),
          sessionStoreProvider.overrideWithValue(store),
          profileRepositoryProvider.overrideWith((ref) => repository),
        ],
        child: child,
      ),
    );
    await tester.pumpAndSettle();
    return store;
  }

  Future<MemorySessionStore> open(
    WidgetTester tester,
    MockProfileRepository repository, {
    Locale locale = const Locale('en'),
  }) => mount(
    tester,
    repository,
    MaterialApp(
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: const ProfilePage(),
    ),
  );

  testWidgets('Home opens profile and settings and Back returns home', (
    tester,
  ) async {
    final dispatcher = tester.platformDispatcher;
    dispatcher.localesTestValue = const [Locale('en')];
    addTearDown(dispatcher.clearLocalesTestValue);
    final repository = loadedRepository();
    await mount(tester, repository, const MindGraphApp());
    verifyNever(repository.getProfile);

    await tester.tap(find.byTooltip('Show menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    expect(find.byType(ProfilePage), findsOneWidget);
    expect(find.text('Ada'), findsOneWidget);
    expect(find.text('Account settings'), findsOneWidget);
    expect(find.text('UTC'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Account settings')).dy,
      greaterThan(tester.getTopLeft(find.text('Personal details')).dy),
    );
    tester.view.physicalSize = const Size(1280, 800);
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('Account settings')).dx,
      greaterThan(tester.getTopLeft(find.text('Personal details')).dx),
    );
    expect(tester.takeException(), isNull);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(ProfilePage), findsNothing);
    expect(find.byTooltip('Show menu'), findsOneWidget);
  });

  testWidgets(
    'retry loads profile and settings, and a conflict preserves the draft',
    (tester) async {
      final repository = loadedRepository();
      when(repository.getProfile).thenThrow(ProfileFailure.unavailable);
      await open(tester, repository);
      expect(
        find.text('The service is unavailable. Try again later.'),
        findsOneWidget,
      );
      when(repository.getProfile).thenAnswer((_) async => profile);
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Ada'), findsOneWidget);
      expect(find.text('UTC'), findsOneWidget);
      when(
        () => repository.updateProfile(any()),
      ).thenThrow(ProfileFailure.emailTaken);
      await tester.enterText(
        find.byType(TextFormField).at(1),
        'taken@example.org',
      );
      await tester.tap(find.text('Save profile'));
      await tester.pumpAndSettle();
      expect(find.text('This email is already in use.'), findsOneWidget);
      expect(find.text('taken@example.org'), findsOneWidget);
    },
  );

  testWidgets('settings retry keeps drafts and displays the saved language', (
    tester,
  ) async {
    final repository = loadedRepository();
    final store = await open(tester, repository);
    final fields = find.byType(TextFormField);
    final save = find.text('Save settings');
    await tester.enterText(fields.first, 'Unsaved name');
    await tester.enterText(fields.at(2), 'fr_FR');
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.textContaining('Enter a language tag'), findsOneWidget);
    verifyNever(() => repository.updateSettings(any()));

    when(
      () => repository.updateSettings(any()),
    ).thenAnswer((_) async => throw ProfileFailure.unavailable);
    await tester.enterText(fields.at(2), 'fr-fr');
    await tester.enterText(fields.at(3), 'Europe/Paris');
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.textContaining('service is unavailable'), findsOneWidget);
    expect(find.text('fr-fr'), findsOneWidget);
    expect(find.text('Europe/Paris'), findsOneWidget);

    when(() => repository.updateSettings(any())).thenAnswer(
      (_) async => AccountSettings(
        userId: profile.id,
        language: 'fr-FR',
        timezone: 'Europe/Paris',
        createdAt: timestamp,
        updatedAt: timestamp,
      ),
    );
    await tester.tap(save);
    await tester.pumpAndSettle();
    final attempts = verify(
      () => repository.updateSettings(captureAny()),
    ).captured.cast<SettingsChanges>();
    expect(attempts.map((edit) => (edit.language, edit.timezone)), [
      ('fr-fr', 'Europe/Paris'),
      ('fr-fr', 'Europe/Paris'),
    ]);
    expect(find.text('Saved'), findsOneWidget);
    expect(find.text('fr-FR'), findsOneWidget);
    expect(find.text('Unsaved name'), findsOneWidget);
    verifyNever(() => repository.updateProfile(any()));
    expect(store.saved, isNotNull);
  });

  testWidgets(
    'Russian password form shows validation and incorrect password errors',
    (tester) async {
      final repository = loadedRepository();
      when(
        () => repository.changePassword(any()),
      ).thenThrow(ProfileFailure.wrongPassword);
      await open(tester, repository, locale: const Locale('ru'));
      expect(find.text('Личные данные'), findsOneWidget);
      expect(find.text('Безопасность'), findsOneWidget);
      final fields = find.byType(TextFormField);
      final submit = find.text('Изменить пароль');
      await tester.enterText(fields.at(4), 'old');
      await tester.enterText(fields.at(5), 'short');
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(find.textContaining('не менее 8 символов'), findsOneWidget);
      verifyNever(() => repository.changePassword(any()));
      await tester.enterText(fields.at(5), 'new password');
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(find.text('Текущий пароль неверен.'), findsOneWidget);
    },
  );

  testWidgets('password retry after a wrong password signs out on success', (
    tester,
  ) async {
    final repository = loadedRepository();
    when(
      () => repository.changePassword(any()),
    ).thenAnswer((_) async => throw ProfileFailure.wrongPassword);
    final store = await open(tester, repository);
    final fields = find.byType(TextFormField);
    final submit = find.text('Change password');
    await tester.enterText(fields.at(5), '\u{1F600}' * 8);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.textContaining('Enter your current password'), findsOneWidget);
    verifyNever(() => repository.changePassword(any()));

    await tester.enterText(fields.at(4), 'wrong');
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.text('The current password is incorrect.'), findsOneWidget);
    expect(store.saved, isNotNull);

    when(() => repository.changePassword(any())).thenAnswer((_) async {});
    await tester.enterText(fields.at(4), 'correct');
    await tester.tap(submit);
    await tester.pumpAndSettle();
    final attempts = verify(
      () => repository.changePassword(captureAny()),
    ).captured.cast<PasswordChange>();
    expect(attempts.map((change) => change.current), ['wrong', 'correct']);
    expect(
      attempts.map((change) => change.next),
      everyElement('\u{1F600}' * 8),
    );
    expect(store.saved, isNull);
    expect(find.text('Sign in to manage your account.'), findsOneWidget);
    expect(fields, findsNothing);
  });

  testWidgets('failed local cleanup after deletion hides the account', (
    tester,
  ) async {
    final repository = loadedRepository();
    when(repository.deleteAccount).thenAnswer((_) async {});
    final store = await open(tester, repository);
    store.onClear = () async => throw IdentityFailure.storageUnavailable;

    await tester.tap(find.widgetWithText(OutlinedButton, 'Delete account'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete account'));
    await tester.pumpAndSettle();

    verify(repository.deleteAccount).called(1);
    expect(find.text('Could not clear the saved session.'), findsOneWidget);
    expect(find.byType(TextFormField), findsNothing);
    expect(find.text('Delete account'), findsNothing);
  });

  testWidgets(
    'deletion requires confirmation and clears the session on success',
    (tester) async {
      final repository = loadedRepository();
      when(repository.deleteAccount).thenAnswer((_) async {});
      final store = await open(tester, repository);
      final delete = find.widgetWithText(OutlinedButton, 'Delete account');
      await tester.tap(delete);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      verifyNever(repository.deleteAccount);
      expect(store.saved, isNotNull);

      await tester.tap(delete);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete account'));
      await tester.pumpAndSettle();
      verify(repository.deleteAccount).called(1);
      expect(store.saved, isNull);
      expect(find.byType(TextFormField), findsNothing);
    },
  );
}
