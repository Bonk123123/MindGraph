import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mindgraph/app/di/cognition_providers.dart';
import 'package:mindgraph/core/errors/failure.dart';
import 'package:mindgraph/core/network/dio_client.dart';
import 'package:mindgraph/features/cognition/presentation/l10n/cognition_strings.dart';
import 'package:mindgraph/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final (failure, updatedText) in [
    (Failure.conflict, 'new 😀 text'),
    (Failure.invalidRequest, 'a'),
  ]) {
    testWidgets('a create rejection ($failure) requires a fresh selection', (
      tester,
    ) async {
      var changed = false;
      var posts = 0;
      final repo = repository((method, path, {body}) async {
        switch ((method, path)) {
          case (HttpMethod.get, '/entries/e/thoughts'):
            return [];
          case (HttpMethod.get, '/entries/e'):
            return changed
                ? {...sourceJson, 'content': updatedText, 'version': 5}
                : sourceJson;
          case (HttpMethod.post, '/entries/e/thoughts'):
            posts++;
            if (posts == 1) {
              expect(body, containsPair('source_start', 1));
              expect(body, containsPair('source_end', 2));
              changed = true;
              throw failure;
            }
            expect(posts, 2);
            expect(body, containsPair('source_start', 0));
            expect(body, containsPair('source_end', 1));
            return {
              ...thoughtJson,
              'origin': 'manual',
              'review_status': 'accepted',
              'type': 'observation',
              'source_start': 0,
              'source_end': 1,
              'entry_version': 5,
            };
          default:
            fail('Unexpected request: $method $path');
        }
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [cognitionRepositoryProvider.overrideWithValue(repo)],
          child: MaterialApp(
            localizationsDelegates: const [CognitionStrings.delegate],
            home: EntryThoughtsPage(entryId: 'e', openSearch: () {}),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final add = find.widgetWithText(FloatingActionButton, 'Add thought');
      final save = find.widgetWithText(FilledButton, 'Save');
      final fields = find.byType(TextFormField);
      final passage = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(SelectableText),
      );
      await tester.tap(add);
      await tester.pumpAndSettle();
      expect(tester.widget<SelectableText>(passage).data, entry.text);
      await tester.enterText(fields.at(0), 'Title');
      await tester.enterText(fields.at(1), 'Content');
      tester.widget<SelectableText>(passage).onSelectionChanged!(
        const TextSelection(baseOffset: 1, extentOffset: 3),
        SelectionChangedCause.keyboard,
      );
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();

      expect(
        find.text(
          'The entry changed. Refresh the entry and select the source again.',
        ),
        findsOneWidget,
      );
      expect(tester.widget<FilledButton>(save).onPressed, isNull);
      expect(posts, 1);
      await tester.tap(find.widgetWithText(TextButton, 'Close'));
      await tester.pumpAndSettle();

      await tester.tap(add);
      await tester.pumpAndSettle();
      expect(tester.widget<SelectableText>(passage).data, updatedText);
      expect(find.text('Selected passage: 😀'), findsNothing);
      await tester.enterText(fields.at(0), 'Title');
      await tester.enterText(fields.at(1), 'Content');
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(find.text('Select text from the entry.'), findsOneWidget);
      expect(posts, 1);

      tester.widget<SelectableText>(passage).onSelectionChanged!(
        const TextSelection(baseOffset: 0, extentOffset: 1),
        SelectionChangedCause.keyboard,
      );
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(posts, 2);
      expect(find.text('Manual thoughts'), findsOneWidget);
      expect(
        find.descendant(
          of: find.widgetWithText(Card, 'Title'),
          matching: find.text(updatedText.substring(0, 1), findRichText: true),
        ),
        findsOneWidget,
      );
    });
  }

  testWidgets('hides a raced excerpt on a fresh installation', (tester) async {
    final racedThought = {
      ...thoughtJson,
      'origin': 'manual',
      'review_status': 'accepted',
      'title': 'Saved thought',
      'entry_version': 5,
    };
    final validThought = {
      ...thoughtJson,
      'id': 'valid',
      'review_status': 'accepted',
      'title': 'Extracted thought',
      'entry_version': 5,
    };
    var posts = 0;
    final repo = repository((method, path, {body}) async {
      switch ((method, path)) {
        case (HttpMethod.get, '/entries/e'):
          return posts == 0
              ? sourceJson
              : {...sourceJson, 'content': 'aX!b', 'version': 5};
        case (HttpMethod.get, '/entries/e/thoughts'):
          return posts == 0 ? [] : [validThought, racedThought];
        case (HttpMethod.post, '/entries/e/thoughts'):
          expect(body, containsPair('source_start', 1));
          expect(body, containsPair('source_end', 2));
          posts++;
          return racedThought;
        case (HttpMethod.patch, '/thoughts/t'):
          expect(body, {'review_status': 'rejected'});
          return {...racedThought, 'review_status': 'rejected'};
        default:
          fail('Unexpected request: $method $path');
      }
    });
    Widget app() => ProviderScope(
      overrides: [cognitionRepositoryProvider.overrideWithValue(repo)],
      child: MaterialApp(
        localizationsDelegates: const [CognitionStrings.delegate],
        home: EntryThoughtsPage(entryId: 'e', openSearch: () {}),
      ),
    );

    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FloatingActionButton, 'Add thought'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'Saved thought');
    await tester.enterText(fields.at(1), 'Content');
    final passage = tester.widget<SelectableText>(find.byType(SelectableText));
    passage.onSelectionChanged!(
      const TextSelection(baseOffset: 1, extentOffset: 3),
      SelectionChangedCause.keyboard,
    );
    await tester.pumpAndSettle();
    final save = find.widgetWithText(FilledButton, 'Save');
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(
      find.text(
        'The thought was saved while the entry changed. Its source highlight was hidden.',
      ),
      findsOneWidget,
    );
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
    await tester.tap(find.widgetWithText(TextButton, 'Close'));
    await tester.pumpAndSettle();

    final savedCard = find.widgetWithText(Card, 'Saved thought');
    final validCard = find.widgetWithText(Card, 'Extracted thought');
    final highlight = find.text('X', findRichText: true);
    void expectSafeExcerpts() {
      expect(savedCard, findsOneWidget);
      expect(validCard, findsOneWidget);
      expect(find.descendant(of: savedCard, matching: highlight), findsNothing);
      expect(
        find.descendant(of: validCard, matching: highlight),
        findsOneWidget,
      );
    }

    expectSafeExcerpts();
    await tester.tap(find.byTooltip('Refresh thoughts'));
    await tester.pumpAndSettle();
    expectSafeExcerpts();

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expectSafeExcerpts();

    final review = find.descendant(
      of: savedCard,
      matching: find.text('Review'),
    );
    await tester.ensureVisible(review);
    await tester.pumpAndSettle();
    await tester.tap(review);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rejected'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: savedCard, matching: find.text('Idea · Rejected')),
      findsOneWidget,
    );
    expectSafeExcerpts();
    expect(posts, 1);
  });

  testWidgets('shows extraction status even when a manual thought exists', (
    tester,
  ) async {
    var status = 'pending';
    var manualThoughts = false;
    final repo = repository((method, path, {body}) async {
      expect(method, HttpMethod.get);
      return switch (path) {
        '/entries/e' => {...sourceJson, 'status': status},
        '/entries/e/thoughts' =>
          manualThoughts
              ? [
                  {...thoughtJson, 'origin': 'manual'},
                ]
              : [],
        _ => fail('Unexpected request: $method $path'),
      };
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [cognitionRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(
          localizationsDelegates: const [CognitionStrings.delegate],
          home: EntryThoughtsPage(entryId: 'e', openSearch: () {}),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Thought extraction is queued'), findsOneWidget);
    expect(find.text('No thoughts for this entry'), findsNothing);

    final refresh = find.byTooltip('Refresh thoughts');
    for (final (nextStatus, title) in [
      ('processing', 'Thought extraction is in progress'),
      ('failed', 'Thought extraction failed'),
      ('outdated', 'Thought extraction is outdated'),
      ('processed', 'No thoughts for this entry'),
    ]) {
      status = nextStatus;
      await tester.tap(refresh);
      await tester.pumpAndSettle();
      expect(find.text(title), findsOneWidget);
      expect(find.text('Thought extraction is queued'), findsNothing);
    }

    status = 'failed';
    manualThoughts = true;
    await tester.tap(refresh);
    await tester.pumpAndSettle();
    expect(find.text('Thought extraction failed'), findsOneWidget);
    expect(find.widgetWithText(Card, 'Title'), findsOneWidget);
    expect(find.text('No thoughts for this entry'), findsNothing);
  });

  testWidgets('a failed source load can be retried from the entry page', (
    tester,
  ) async {
    var sourceRequests = 0;
    final repo = repository((method, path, {body}) async {
      switch ((method, path)) {
        case (HttpMethod.get, '/entries/e/thoughts'):
          return [thoughtJson];
        case (HttpMethod.get, '/entries/e'):
          if (++sourceRequests == 1) throw Failure.offline;
          return sourceJson;
        default:
          fail('Unexpected request: $method $path');
      }
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [cognitionRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(
          localizationsDelegates: const [CognitionStrings.delegate],
          home: EntryThoughtsPage(entryId: 'e', openSearch: () {}),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Could not load entry thoughts'), findsOneWidget);
    expect(find.text('Check your connection and try again.'), findsOneWidget);
    expect(find.text('No thoughts for this entry'), findsNothing);
    expect(find.widgetWithText(Card, 'Title'), findsNothing);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Retry'));
    await tester.pumpAndSettle();

    expect(sourceRequests, 2);
    expect(find.text('Could not load entry thoughts'), findsNothing);
    expect(find.widgetWithText(Card, 'Title'), findsOneWidget);
    expect(find.text('😀', findRichText: true), findsOneWidget);
  });

  testWidgets(
    'refreshes failed extraction and displays the extracted thought',
    (tester) async {
      var status = 'failed';
      final repo = repository((method, path, {body}) async {
        expect(method, HttpMethod.get);
        return switch (path) {
          '/entries/e' => {...sourceJson, 'status': status},
          '/entries/e/thoughts' => status == 'processed' ? [thoughtJson] : [],
          _ => fail('Unexpected request: $method $path'),
        };
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [cognitionRepositoryProvider.overrideWithValue(repo)],
          child: MaterialApp(
            localizationsDelegates: const [CognitionStrings.delegate],
            home: EntryThoughtsPage(entryId: 'e', openSearch: () {}),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final failed = find.text('Thought extraction failed');
      final refresh = find.widgetWithText(OutlinedButton, 'Refresh thoughts');
      expect(failed, findsOneWidget);
      expect(find.text('No thoughts for this entry'), findsNothing);

      status = 'processing';
      await tester.tap(refresh);
      await tester.pumpAndSettle();
      expect(failed, findsNothing);
      expect(refresh, findsNothing);
      expect(find.text('Thought extraction is in progress'), findsOneWidget);

      status = 'processed';
      await tester.tap(find.byTooltip('Refresh thoughts'));
      await tester.pumpAndSettle();
      expect(find.text('Thought extraction is in progress'), findsNothing);
      expect(find.text('Extracted thoughts'), findsOneWidget);
      expect(find.widgetWithText(Card, 'Title'), findsOneWidget);
    },
  );

  testWidgets('creates from an emoji selection and patches only the edit', (
    tester,
  ) async {
    final manual = {
      ...thoughtJson,
      'origin': 'manual',
      'review_status': 'accepted',
      'type': 'observation',
    };
    final writes = <HttpMethod>[];
    var saved = manual;
    var sourceChanged = false;
    final repo = repository((method, path, {body}) async {
      switch ((method, path)) {
        case (HttpMethod.get, '/entries/e'):
          return sourceChanged
              ? {...sourceJson, 'content': 'aXb', 'version': 5}
              : sourceJson;
        case (HttpMethod.get, '/entries/e/thoughts'):
          return writes.isEmpty ? [] : [saved];
        case (HttpMethod.post, '/entries/e/thoughts'):
          writes.add(method);
          expect(body, {
            'title': 'Title',
            'content': 'Content',
            'type': 'observation',
            'source_start': 1,
            'source_end': 2,
          });
          return manual;
        case (HttpMethod.patch, '/thoughts/t'):
          writes.add(method);
          expect(body, {'title': 'Retitled'});
          saved = {...manual, 'title': 'Retitled'};
          return saved;
        default:
          fail('Unexpected request: $method $path');
      }
    });
    Widget app() => ProviderScope(
      overrides: [cognitionRepositoryProvider.overrideWithValue(repo)],
      child: MaterialApp(
        localizationsDelegates: const [CognitionStrings.delegate],
        home: EntryThoughtsPage(entryId: 'e', openSearch: () {}),
      ),
    );
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(find.text('No thoughts for this entry'), findsOneWidget);

    await tester.tap(find.widgetWithText(FloatingActionButton, 'Add thought'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextFormField);
    final save = find.widgetWithText(FilledButton, 'Save');
    await tester.enterText(fields.at(0), ' Title ');
    await tester.enterText(fields.at(1), ' Content ');
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('Select text from the entry.'), findsOneWidget);
    expect(writes, isEmpty);

    final source = tester.widget<SelectableText>(
      find.byWidgetPredicate(
        (widget) => widget is SelectableText && widget.data == entry.text,
      ),
    );
    source.onSelectionChanged!(
      const TextSelection(baseOffset: 3, extentOffset: 1),
      SelectionChangedCause.keyboard,
    );
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Manual thoughts'), findsOneWidget);
    expect(find.text('Observation · Accepted'), findsOneWidget);
    expect(find.text('😀', findRichText: true), findsOneWidget);

    final edit = find.widgetWithText(TextButton, 'Edit');
    await tester.ensureVisible(edit);
    await tester.tap(edit);
    await tester.pumpAndSettle();
    await tester.enterText(fields.at(0), ' Retitled ');
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Retitled'), findsOneWidget);
    expect(writes, [HttpMethod.post, HttpMethod.patch]);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await (await SharedPreferences.getInstance()).reload();
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(find.text('Retitled'), findsOneWidget);
    expect(find.text('😀', findRichText: true), findsOneWidget);

    sourceChanged = true;
    await tester.tap(find.byTooltip('Refresh thoughts'));
    await tester.pumpAndSettle();
    final card = find.widgetWithText(Card, 'Retitled');
    expect(card, findsOneWidget);
    expect(
      find.descendant(of: card, matching: find.byType(SelectableText)),
      findsOneWidget,
    );
    expect(find.text('Content', findRichText: true), findsOneWidget);
    expect(writes, [HttpMethod.post, HttpMethod.patch]);
  });

  const editorLabels = {
    'en': (
      edit: 'Edit',
      title: 'Edit thought',
      save: 'Save',
      invalidImportance: 'Enter a number from 0 to 1.',
      offline: 'Check your connection and try again.',
    ),
    'ru': (
      edit: 'Редактировать',
      title: 'Редактировать мысль',
      save: 'Сохранить',
      invalidImportance: 'Введите число от 0 до 1.',
      offline: 'Проверьте подключение и попробуйте ещё раз.',
    ),
  };
  for (final MapEntry(key: language, value: labels) in editorLabels.entries) {
    testWidgets('validates edits and retries a failed save in $language', (
      tester,
    ) async {
      final patches = <Map<String, Object?>>[];
      final repo = repository((method, path, {body}) async {
        switch ((method, path)) {
          case (HttpMethod.get, '/entries/e'):
            return sourceJson;
          case (HttpMethod.get, '/entries/e/thoughts'):
            return [thoughtJson];
          case (HttpMethod.patch, '/thoughts/t'):
            final patch = body!;
            patches.add(patch);
            if (patches.length == 1) throw Failure.offline;
            return {...thoughtJson, ...patch};
          default:
            fail('Unexpected request: $method $path');
        }
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [cognitionRepositoryProvider.overrideWithValue(repo)],
          child: MaterialApp(
            locale: Locale(language),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Builder(
              builder: (context) => Localizations.override(
                context: context,
                delegates: const [CognitionStrings.delegate],
                child: EntryThoughtsPage(entryId: 'e', openSearch: () {}),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(TextButton, labels.edit));
      await tester.pumpAndSettle();
      final dialog = find.byType(AlertDialog);
      expect(find.widgetWithText(AlertDialog, labels.title), findsOneWidget);
      final fields = find.descendant(
        of: dialog,
        matching: find.byType(TextFormField),
      );
      final save = find.widgetWithText(FilledButton, labels.save);
      await tester.enterText(fields.at(0), 'Revised title');
      await tester.enterText(fields.at(2), '1.5');
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(find.text(labels.invalidImportance), findsOneWidget);
      expect(patches, isEmpty);

      await tester.enterText(fields.at(2), '0.5');
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(find.text(labels.invalidImportance), findsNothing);
      expect(
        find.descendant(of: dialog, matching: find.text(labels.offline)),
        findsOneWidget,
      );
      expect(
        tester.widget<TextFormField>(fields.at(0)).controller!.text,
        'Revised title',
      );
      expect(
        tester.widget<TextFormField>(fields.at(2)).controller!.text,
        '0.5',
      );
      expect(patches, [
        {'title': 'Revised title', 'importance': 0.5},
      ]);

      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(dialog, findsNothing);
      expect(find.widgetWithText(Card, 'Revised title'), findsOneWidget);
      expect(patches, [
        {'title': 'Revised title', 'importance': 0.5},
        {'title': 'Revised title', 'importance': 0.5},
      ]);
    });
  }

  testWidgets('entry page highlights matching source and confirms deletion', (
    tester,
  ) async {
    var deletes = 0;
    final repo = repository((method, path, {body}) async {
      if (path == '/entries/e') return sourceJson;
      if (path == '/entries/e/thoughts') {
        return [
          thoughtJson,
          {
            ...thoughtJson,
            'id': 'manual',
            'title': 'Manual thought',
            'entry_version': 3,
            'origin': 'manual',
            'review_status': 'accepted',
          },
        ];
      }
      expect((method, path), (HttpMethod.delete, '/thoughts/t'));
      deletes++;
      return null;
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [cognitionRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(
          localizationsDelegates: const [CognitionStrings.delegate],
          home: EntryThoughtsPage(entryId: 'e', openSearch: () {}),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Extracted thoughts'), findsOneWidget);
    expect(find.text('Manual thoughts'), findsOneWidget);
    expect(find.text('😀', findRichText: true), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, 'Delete').first);
    await tester.pumpAndSettle();
    expect(find.text('Delete thought?'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();
    expect(deletes, 0);

    await tester.tap(find.widgetWithText(TextButton, 'Delete').first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(deletes, 1);
    expect(find.text('Title'), findsNothing);
    expect(find.text('Manual thought'), findsOneWidget);
    expect(find.text('😀', findRichText: true), findsNothing);
  });
}
