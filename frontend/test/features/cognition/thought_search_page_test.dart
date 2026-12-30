import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mindgraph/app/app.dart';
import 'package:mindgraph/app/di/app_providers.dart';
import 'package:mindgraph/app/di/cognition_providers.dart';
import 'package:mindgraph/app/di/identity_providers.dart';
import 'package:mindgraph/core/errors/failure.dart';
import 'package:mindgraph/core/network/dio_client.dart';
import 'package:mindgraph/features/cognition/presentation/l10n/cognition_strings.dart';

import '../identity/fakes.dart';
import 'fixtures.dart';

void main() {
  testWidgets('search controls and results scroll with the keyboard open', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(640, 360);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetViewInsets);

    final repo = repository((method, path, {body}) async {
      expect((method, path), (HttpMethod.post, '/search'));
      expect(body?['query'], 'match');
      return [
        {'thought': thoughtJson, 'similarity': null},
      ];
    });
    final openedEntries = <String>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [cognitionRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(
          localizationsDelegates: const [CognitionStrings.delegate],
          home: ThoughtSearchPage(openEntry: openedEntries.add),
        ),
      ),
    );

    await tester.enterText(find.byType(TextField), 'match');
    tester.view.viewInsets = const FakeViewPadding(bottom: 215);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    final search = find.widgetWithText(FilledButton, 'Search');
    expect(search.hitTestable(), findsNothing);
    await tester.ensureVisible(search);
    await tester.pumpAndSettle();
    await tester.tap(search.hitTestable());
    await tester.pumpAndSettle();

    final result = find.widgetWithText(ListTile, 'Title');
    final scrollable = find.byWidgetPredicate(
      (widget) =>
          widget is Scrollable && widget.axisDirection == AxisDirection.down,
    );
    await tester.scrollUntilVisible(result, 30, scrollable: scrollable);
    await tester.pumpAndSettle();
    await tester.tap(result.hitTestable());
    expect(openedEntries, [thoughtJson['entry_id']]);
    final clear = find.byTooltip('Clear text');
    await tester.scrollUntilVisible(clear, -30, scrollable: scrollable);
    await tester.pumpAndSettle();
    await tester.tap(clear);
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      isEmpty,
    );
    expect(result, findsNothing);
    expect(tester.takeException(), isNull);
  });

  const routeLabels = {
    'en': (
      searchThoughts: 'Search thoughts',
      signIn: 'Sign in',
      searchTitle: 'Thought search',
      search: 'Search',
      hybridError: 'Hybrid search is unavailable. Try text search.',
      textMode: 'Text',
      noMatches: 'No matching thoughts',
      entryTitle: 'Entry thoughts',
      extracted: 'Extracted thoughts',
      metadata: 'Idea · Pending',
      delete: 'Delete',
      deletePrompt: 'Delete thought?',
      cancel: 'Cancel',
      openEntry: 'Open entry thoughts',
      open: 'Open',
      emptyEntry: 'No thoughts for this entry',
      addThought: 'Add thought',
      save: 'Save',
      titleError: 'Enter a title of 1–200 characters.',
    ),
    'ru': (
      searchThoughts: 'Поиск по мыслям',
      signIn: 'Войти',
      searchTitle: 'Поиск мыслей',
      search: 'Найти',
      hybridError: 'Гибридный поиск недоступен. Попробуйте поиск по тексту.',
      textMode: 'По тексту',
      noMatches: 'Мысли не найдены',
      entryTitle: 'Мысли записи',
      extracted: 'Извлечённые мысли',
      metadata: 'Идея · Ожидает проверки',
      delete: 'Удалить',
      deletePrompt: 'Удалить мысль?',
      cancel: 'Отмена',
      openEntry: 'Открыть мысли записи',
      open: 'Открыть',
      emptyEntry: 'В этой записи пока нет мыслей',
      addThought: 'Добавить мысль',
      save: 'Сохранить',
      titleError: 'Введите заголовок длиной от 1 до 200 символов.',
    ),
  };
  for (final MapEntry(key: language, value: labels) in routeLabels.entries) {
    testWidgets('signs in, searches, and opens entry thoughts in $language', (
      tester,
    ) async {
      final dispatcher = tester.platformDispatcher;
      dispatcher.localesTestValue = [Locale(language)];
      addTearDown(dispatcher.clearLocalesTestValue);
      final result = {...thoughtJson, 'entry_id': 'result-entry'};
      final searches = <(Object?, Object?)>[];
      final repo = repository((method, path, {body}) async {
        switch ((method, path)) {
          case (HttpMethod.post, '/search'):
            final request = body!;
            expect(request['limit'], 20);
            searches.add((request['query'], request['mode']));
            if (request['mode'] == 'hybrid') throw Failure.serviceUnavailable;
            if (request['query'] == 'missing') return [];
            return [
              {'thought': result, 'similarity': null},
            ];
          case (HttpMethod.get, '/entries/result-entry/thoughts'):
            return [result];
          case (HttpMethod.get, '/entries/result-entry'):
            return {...sourceJson, 'id': 'result-entry'};
          case (HttpMethod.get, '/entries/empty-entry/thoughts'):
            return [];
          case (HttpMethod.get, '/entries/empty-entry'):
            return {...sourceJson, 'id': 'empty-entry'};
          default:
            fail('Unexpected request: $method $path');
        }
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cognitionRepositoryProvider.overrideWithValue(repo),
            sessionStoreProvider.overrideWithValue(MemorySessionStore()),
            identityRepositoryProvider.overrideWithValue(
              FakeIdentityRepository()
                ..onSignIn = (credentials) async {
                  expect(credentials.email, 'reader@example.test');
                  return pair('reader');
                },
            ),
          ],
          child: const MindGraphApp(),
        ),
      );
      await tester.pumpAndSettle();
      ProviderScope.containerOf(
        tester.element(find.byType(MindGraphApp)),
      ).read(routerProvider).go('/thoughts/search');
      await tester.pumpAndSettle();
      final signInFields = find.byType(TextFormField);
      await tester.enterText(signInFields.at(0), 'reader@example.test');
      await tester.enterText(signInFields.at(1), 'password');
      await tester.tap(find.widgetWithText(FilledButton, labels.signIn));
      await tester.pumpAndSettle();

      expect(find.text(labels.searchTitle), findsOneWidget);
      final query = find.byType(TextField);
      final search = find.widgetWithText(FilledButton, labels.search);
      await tester.enterText(query, 'missing');
      await tester.tap(search);
      await tester.pumpAndSettle();
      expect(find.text(labels.hybridError), findsOneWidget);

      await tester.tap(find.text(labels.textMode));
      await tester.pumpAndSettle();
      expect(find.text(labels.noMatches), findsOneWidget);

      await tester.enterText(query, 'match');
      await tester.tap(search);
      await tester.pumpAndSettle();
      expect(searches, [
        ('missing', 'hybrid'),
        ('missing', 'text'),
        ('match', 'text'),
      ]);

      await tester.tap(find.widgetWithText(ListTile, 'Title'));
      await tester.pumpAndSettle();
      expect(find.text(labels.entryTitle), findsOneWidget);
      expect(find.text(labels.extracted), findsOneWidget);
      expect(find.text(labels.metadata), findsOneWidget);
      expect(find.text('😀', findRichText: true), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, labels.delete));
      await tester.pumpAndSettle();
      expect(find.text(labels.deletePrompt), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, labels.cancel));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ListTile, 'Title'), findsOneWidget);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      ProviderScope.containerOf(
        tester.element(find.byType(MindGraphApp)),
      ).read(routerProvider).go('/entries/empty-entry/thoughts');
      await tester.pumpAndSettle();
      expect(find.text(labels.entryTitle), findsOneWidget);
      expect(find.text(labels.emptyEntry), findsOneWidget);

      final container = ProviderScope.containerOf(
        tester.element(find.byType(EntryThoughtsPage)),
      );
      await tester.tap(
        find.widgetWithText(FloatingActionButton, labels.addThought),
      );
      await tester.pumpAndSettle();
      final editor = find.byType(AlertDialog);
      expect(
        find.descendant(of: editor, matching: find.text(labels.addThought)),
        findsOneWidget,
      );
      expect(find.text(entry.text, findRichText: true), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, labels.save));
      await tester.pumpAndSettle();
      expect(find.text(labels.titleError), findsOneWidget);

      await container
          .read(sessionControllerProvider.notifier)
          .invalidateLocalSession();
      await tester.pumpAndSettle();
      expect(find.widgetWithText(FilledButton, labels.signIn), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text(entry.text, findRichText: true), findsNothing);
    });
  }
}
