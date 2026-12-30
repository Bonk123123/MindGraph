import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mindgraph/app/app.dart';
import 'package:mindgraph/app/di/app_providers.dart';
import 'package:mindgraph/app/di/identity_providers.dart';
import 'package:mindgraph/app/di/journal_providers.dart';
import 'package:mindgraph/features/identity/domain/session_tokens.dart';
import 'package:mindgraph/features/journal/application/journal_failure.dart';
import 'package:mindgraph/features/journal/domain/entry.dart';
import 'package:mindgraph/features/journal/presentation/journal_page.dart';
import 'package:mindgraph/l10n/app_localizations.dart';

import '../identity/fakes.dart';
import 'fake_entry_repository.dart';

Widget journalApp(
  FakeEntryRepository repository, {
  Locale? locale,
  Widget home = const JournalPage(),
}) => ProviderScope(
  overrides: [
    journalSessionIdProvider.overrideWithValue(Object()),
    journalRepositoryProvider.overrideWith((ref) => repository),
  ],
  child: MaterialApp(
    locale: locale,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: home,
  ),
);

void main() {
  testWidgets(
    'the embedded journal observes only unfinished entries while visible',
    (tester) async {
      final pending = makeEntry('pending', status: EntryStatus.pending);
      final complete = makeEntry('complete');
      final reads = <String>[];
      final delayed = Completer<Entry>();
      final repo = FakeEntryRepository()
        ..onList = (_) async {
          return [pending, complete];
        }
        ..onGet = (id) {
          reads.add(id);
          return reads.length == 1
              ? delayed.future
              : Future.value(pending.withStatus(EntryStatus.processed));
        };
      final active = ValueNotifier(true);
      addTearDown(active.dispose);
      await tester.pumpWidget(
        journalApp(
          repo,
          home: ValueListenableBuilder<bool>(
            valueListenable: active,
            builder: (context, visible, _) =>
                JournalPage(embedded: true, active: visible),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(AppBar), findsNothing);
      expect(find.byType(FloatingActionButton), findsNothing);
      expect(find.text('Pending'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      expect(reads, [pending.id]);

      active.value = false;
      await tester.pump();
      delayed.complete(pending.withStatus(EntryStatus.processed));
      await tester.pump(const Duration(seconds: 4));
      expect(reads, [pending.id]);
      expect(find.text('Pending'), findsOneWidget);

      active.value = true;
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.text('Processed'), findsNWidgets(2));
      await tester.pump(const Duration(seconds: 4));
      expect(reads, [pending.id, pending.id]);
    },
  );

  testWidgets('signs in from the journal and returns home', (tester) async {
    var listRequests = 0;
    var signInAttempts = 0;
    final repo = FakeEntryRepository()
      ..onList = (_) async {
        listRequests++;
        return [];
      };
    final store = MemorySessionStore();
    final tokens = SessionTokens(
      accessToken: 'test-access',
      refreshToken: 'test-refresh',
      accessExpiresAt: DateTime.now().add(const Duration(minutes: 5)),
    );
    final identity = FakeIdentityRepository()
      ..onSignIn = (credentials) async {
        expect(credentials.email, 'reader@example.test');
        if (++signInAttempts == 1) {
          expect(credentials.password, 'wrong password');
          throw IdentityFailure.invalidCredentials;
        }
        expect(credentials.password, 'test password');
        return tokens;
      };
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionStoreProvider.overrideWithValue(store),
          identityRepositoryProvider.overrideWithValue(identity),
          journalRepositoryProvider.overrideWith((ref) => repo),
        ],
        child: const MindGraphApp(),
      ),
    );
    await tester.pumpAndSettle();
    ProviderScope.containerOf(
      tester.element(find.byType(MindGraphApp)),
    ).read(routerProvider).go('/journal');
    await tester.pumpAndSettle();
    expect(find.text('Sign in to view your journal'), findsOneWidget);
    expect(listRequests, 0);

    await tester.enterText(
      find.widgetWithText(TextField, 'Email'),
      'reader@example.test',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Password'),
      'wrong password',
    );
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    expect(find.text('The email or password is incorrect.'), findsOneWidget);
    expect(listRequests, 0);
    expect(store.saved, isNull);

    await tester.enterText(
      find.widgetWithText(TextField, 'Password'),
      'test password',
    );
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();

    expect(signInAttempts, 2);
    expect(store.saved, same(tokens));
    expect(listRequests, 1);
    expect(find.text('No entries'), findsOneWidget);

    await tester.tap(find.text('Map'));
    await tester.pumpAndSettle();
    expect(find.text('MindGraph'), findsOneWidget);
  });

  testWidgets('preserves the next page after viewing and editing its entry', (
    tester,
  ) async {
    final firstPage = List.generate(50, (index) => makeEntry('first-$index'));
    final lastEntry = makeEntry('last', status: EntryStatus.outdated);
    final editedEntry = makeEntry(
      'last',
      content: 'Edited last',
      status: EntryStatus.pending,
      version: 2,
    );
    final requests = <({int limit, int offset})>[];
    final repo = FakeEntryRepository()
      ..onList = (page) async {
        requests.add((limit: page.limit, offset: page.offset));
        return switch (page.offset) {
          0 => firstPage,
          50 => [lastEntry],
          _ => throw StateError('Unexpected page offset: ${page.offset}'),
        };
      }
      ..onGet = (id) async {
        expect(id, lastEntry.id);
        return lastEntry;
      }
      ..onUpdate = (id, content) async {
        expect(id, lastEntry.id);
        expect(content.value, editedEntry.content.value);
        return editedEntry;
      };

    await tester.pumpWidget(journalApp(repo));
    await tester.pumpAndSettle();
    expect(find.text('Entry first-0'), findsOneWidget);
    expect(requests, [(limit: 50, offset: 0)]);

    final loadMore = find.widgetWithText(OutlinedButton, 'Load more');
    await tester.scrollUntilVisible(loadMore, 350);
    await tester.pumpAndSettle();
    await tester.tap(loadMore);
    await tester.pumpAndSettle();
    expect(requests, [(limit: 50, offset: 0), (limit: 50, offset: 50)]);

    final lastTile = find.widgetWithText(ListTile, 'Entry last');
    await tester.scrollUntilVisible(lastTile, 200);
    await tester.pumpAndSettle();
    expect(loadMore, findsNothing);
    await tester.tap(lastTile);
    await tester.pumpAndSettle();
    final detail = tester.widget<SelectableText>(find.byType(SelectableText));
    expect(detail.data, lastEntry.content.value);
    expect(find.text('Outdated'), findsOneWidget);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(lastTile, findsOneWidget);
    expect(requests, [(limit: 50, offset: 0), (limit: 50, offset: 50)]);

    await tester.tap(lastTile);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Edit entry'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), editedEntry.content.value);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Pending'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    final editedTile = find.widgetWithText(ListTile, 'Edited last');
    expect(editedTile, findsOneWidget);
    expect(
      find.descendant(of: editedTile, matching: find.textContaining('Pending')),
      findsOneWidget,
    );
    expect(lastTile, findsNothing);
    expect(loadMore, findsNothing);
    expect(requests, [(limit: 50, offset: 0), (limit: 50, offset: 50)]);
  });

  testWidgets(
    'keeps the draft after failure, then creates, edits and deletes',
    (tester) async {
      var createAttempts = 0;
      var deleteAttempts = 0;
      Entry? stored;
      final repo = FakeEntryRepository()
        ..onList = (_) async {
          return [if (stored case final Entry entry) entry];
        }
        ..onCreate = (content) async {
          if (++createAttempts == 1) throw JournalFailure.unavailable;
          final entry = makeEntry('one', content: content.value);
          stored = entry;
          return entry;
        }
        ..onGet = (_) async {
          return stored!;
        }
        ..onUpdate = (id, content) async {
          final entry = makeEntry(id, content: content.value, version: 2);
          stored = entry;
          return entry;
        }
        ..onDelete = (_) async {
          deleteAttempts++;
          stored = null;
        };

      await tester.pumpWidget(journalApp(repo));
      await tester.pumpAndSettle();
      expect(find.text('No entries'), findsOneWidget);
      await tester.tap(find.byTooltip('New entry'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Draft');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('The journal request failed.'), findsOneWidget);
      expect(find.text('Draft'), findsOneWidget);

      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Draft'), findsOneWidget);
      await tester.tap(find.byTooltip('Edit entry'));
      await tester.pumpAndSettle();
      expect(find.text('Draft'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Edited');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Edited'), findsOneWidget);

      await tester.tap(find.byTooltip('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(deleteAttempts, 0);
      await tester.tap(find.byTooltip('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(deleteAttempts, 1);
      expect(find.text('No entries'), findsOneWidget);
    },
  );

  for (final rootNavigator in [false, true]) {
    final navigatorName = rootNavigator ? 'root' : 'nested';
    testWidgets(
      'opens the created entry after the $navigatorName cover closes',
      (tester) async {
        final entry = makeEntry(
          'one',
          content: 'New draft',
          status: EntryStatus.pending,
        );
        final creation = Completer<Entry>();
        var createCalls = 0;
        final reads = <String>[];
        final repo = FakeEntryRepository()
          ..onList = (_) async {
            return [];
          }
          ..onCreate = (content) {
            expect(content.value, entry.content.value);
            createCalls++;
            return creation.future;
          }
          ..onGet = (id) async {
            reads.add(id);
            return entry.withStatus(EntryStatus.processed);
          };

        await tester.pumpWidget(journalApp(repo));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('New entry'));
        await tester.pumpAndSettle();
        final editor = find.byType(TextField);
        final navigator = Navigator.of(
          tester.element(editor),
          rootNavigator: rootNavigator,
        );
        await tester.enterText(editor, entry.content.value);
        await tester.tap(find.text('Save'));
        await tester.pump();
        expect(createCalls, 1);

        final cover = MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('Cover')),
        );
        unawaited(navigator.push<void>(cover));
        await tester.pumpAndSettle();
        creation.complete(entry);
        await tester.pumpAndSettle();

        expect(cover.isCurrent, isTrue);
        expect(reads, isEmpty);
        navigator.pop();
        await tester.pumpAndSettle();

        expect(editor, findsNothing);
        expect(find.text('Save'), findsNothing);
        expect(
          tester.widget<SelectableText>(find.byType(SelectableText)).data,
          entry.content.value,
        );
        expect(reads, [entry.id]);
        expect(createCalls, 1);
      },
    );
  }

  for (final rootNavigator in [false, true]) {
    final navigatorName = rootNavigator ? 'root' : 'nested';
    testWidgets('applies a saved edit after the $navigatorName cover closes', (
      tester,
    ) async {
      final original = makeEntry('one');
      final edited = makeEntry(
        'one',
        content: 'Revised draft',
        version: 2,
        status: EntryStatus.pending,
      );
      final update = Completer<Entry>();
      final submissions = <String>[];
      final reads = <String>[];
      final repo = FakeEntryRepository()
        ..onList = (_) async {
          return [original];
        }
        ..onGet = (id) async {
          reads.add(id);
          return reads.length == 1
              ? original
              : edited.withStatus(EntryStatus.processed);
        }
        ..onUpdate = (id, content) {
          expect(id, original.id);
          submissions.add(content.value);
          return update.future;
        };

      await tester.pumpWidget(journalApp(repo));
      await tester.pumpAndSettle();
      await tester.tap(find.text(original.content.value));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Edit entry'));
      await tester.pumpAndSettle();
      final editor = find.byType(TextField);
      final navigator = Navigator.of(
        tester.element(editor),
        rootNavigator: rootNavigator,
      );
      await tester.enterText(editor, edited.content.value);
      await tester.tap(find.text('Save'));
      await tester.pump();
      expect(submissions, [edited.content.value]);

      final cover = MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('Cover')),
      );
      unawaited(navigator.push<void>(cover));
      await tester.pumpAndSettle();
      update.complete(edited);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 4));

      expect(cover.isCurrent, isTrue);
      expect(reads, [original.id]);
      final save = tester.widget<FilledButton>(
        find.byType(FilledButton, skipOffstage: false),
      );
      expect(save.onPressed, isNull);
      final draft = tester.widget<TextField>(
        find.byType(TextField, skipOffstage: false),
      );
      expect(draft.readOnly, isTrue);

      navigator.pop();
      await tester.pumpAndSettle();
      expect(editor, findsNothing);
      expect(find.text('Pending'), findsOneWidget);
      expect(
        tester.widget<SelectableText>(find.byType(SelectableText)).data,
        edited.content.value,
      );
      expect(submissions, [edited.content.value]);

      await tester.pump(const Duration(seconds: 2));
      expect(reads, [original.id, edited.id]);
      expect(find.text('Processed'), findsOneWidget);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      final tile = find.widgetWithText(ListTile, edited.content.value);
      expect(tile, findsOneWidget);
      expect(
        find.descendant(of: tile, matching: find.textContaining('Processed')),
        findsOneWidget,
      );
    });
  }

  testWidgets('keeps unsaved edit text after a recoverable failure', (
    tester,
  ) async {
    const draft = '  Revised draft  ';
    var stored = makeEntry('one', content: 'Original');
    final submitted = <String>[];
    final repo = FakeEntryRepository()
      ..onList = (_) async {
        return [stored];
      }
      ..onGet = (_) async {
        return stored;
      }
      ..onUpdate = (id, content) async {
        submitted.add(content.value);
        if (submitted.length == 1) throw JournalFailure.unavailable;
        return stored = makeEntry(id, content: content.value, version: 2);
      };

    await tester.pumpWidget(journalApp(repo));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Original'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Edit entry'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), draft);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(find.text('The journal request failed.'), findsOneWidget);
    final editor = tester.widget<TextField>(find.byType(TextField));
    expect(editor.controller?.text, draft);
    expect(stored.content.value, 'Original');

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    final detail = tester.widget<SelectableText>(find.byType(SelectableText));
    expect(detail.data, draft);
    expect(submitted, [draft, draft]);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ListTile, draft), findsOneWidget);
  });

  testWidgets('ending the session removes the detail and stops polling', (
    tester,
  ) async {
    final session = StateProvider<Object?>((ref) => Object());
    var reads = 0;
    final pending = makeEntry('one', status: EntryStatus.pending);
    final repo = FakeEntryRepository()
      ..onList = (_) async {
        return [pending];
      }
      ..onGet = (_) async {
        reads++;
        return pending;
      };
    final container = ProviderContainer(
      overrides: [
        sessionStoreProvider.overrideWithValue(MemorySessionStore()),
        journalSessionIdProvider.overrideWith((ref) => ref.watch(session)),
        journalRepositoryProvider.overrideWith((ref) => repo),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: JournalPage()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Entry one'));
    await tester.pumpAndSettle();
    expect(reads, 1);
    expect(find.text('Pending'), findsOneWidget);

    container.read(session.notifier).state = null;
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 4));
    expect(reads, 1);
    expect(find.text('Sign in to view your journal'), findsOneWidget);
  });

  testWidgets('leaving detail ignores an in-flight poll', (tester) async {
    final pending = makeEntry('one', status: EntryStatus.pending);
    final outdated = makeEntry('two', status: EntryStatus.outdated);
    final latePoll = Completer<Entry>();
    final reads = <String>[];
    final repo = FakeEntryRepository()
      ..onList = (_) async {
        return [pending, outdated];
      }
      ..onGet = (id) {
        reads.add(id);
        return switch (reads.length) {
          1 => Future.value(pending),
          2 => latePoll.future,
          3 => Future.value(outdated),
          _ => throw StateError('Unexpected detail read'),
        };
      };

    await tester.pumpWidget(journalApp(repo));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Entry one'));
    await tester.pumpAndSettle();
    expect(find.text('Pending'), findsOneWidget);

    await tester.pump(const Duration(seconds: 2));
    expect(reads, ['one', 'one']);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Entry two'));
    await tester.pumpAndSettle();
    expect(find.text('Outdated'), findsOneWidget);

    latePoll.complete(
      makeEntry(
        'one',
        content: 'Stale content',
        status: EntryStatus.processing,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
    expect(reads, ['one', 'one', 'two']);
    expect(find.text('Outdated'), findsOneWidget);
    final detail = tester.widget<SelectableText>(find.byType(SelectableText));
    expect(detail.data, 'Entry two');
    expect(find.text('Stale content'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final rootNavigator in [false, true]) {
    final navigatorName = rootNavigator ? 'root' : 'nested';
    testWidgets('a $navigatorName cover pauses detail polling', (tester) async {
      final pending = makeEntry('one', status: EntryStatus.pending);
      final stale = makeEntry('one', content: 'Stale content');
      final fresh = makeEntry('one', content: 'Fresh content');
      final inFlight = Completer<Entry>();
      var reads = 0;
      final repo = FakeEntryRepository()
        ..onList = (_) async {
          return [pending];
        }
        ..onGet = (_) {
          return switch (++reads) {
            1 => Future.value(pending),
            2 => inFlight.future,
            3 => Future.value(fresh),
            _ => throw StateError('Unexpected detail read'),
          };
        };

      await tester.pumpWidget(journalApp(repo));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Entry one'));
      await tester.pumpAndSettle();
      expect(find.text('Pending'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      expect(reads, 2);

      final navigator = Navigator.of(
        tester.element(find.byType(SelectableText)),
        rootNavigator: rootNavigator,
      );
      unawaited(
        navigator.push<void>(
          MaterialPageRoute(
            builder: (_) => const Scaffold(body: Text('Cover')),
          ),
        ),
      );
      inFlight.complete(stale);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 4));
      expect(find.text('Cover'), findsOneWidget);
      expect(reads, 2);

      navigator.pop();
      await tester.pumpAndSettle();
      expect(find.text('Pending'), findsOneWidget);
      expect(
        tester.widget<SelectableText>(find.byType(SelectableText)).data,
        pending.content.value,
      );
      expect(reads, 2);

      await tester.pump(const Duration(seconds: 2));
      expect(reads, 3);
      expect(find.text('Processed'), findsOneWidget);
      expect(
        tester.widget<SelectableText>(find.byType(SelectableText)).data,
        fresh.content.value,
      );
    });
  }

  testWidgets('a scheduled poll waits until the detail is uncovered', (
    tester,
  ) async {
    final processing = makeEntry('one', status: EntryStatus.processing);
    final processed = makeEntry('one');
    final reads = <String>[];
    final repo = FakeEntryRepository()
      ..onList = (_) async {
        return [processing];
      }
      ..onGet = (id) async {
        reads.add(id);
        return reads.length == 1 ? processing : processed;
      };

    await tester.pumpWidget(journalApp(repo));
    await tester.pumpAndSettle();
    await tester.tap(find.text(processing.content.value));
    await tester.pumpAndSettle();
    expect(find.text('Processing'), findsOneWidget);
    expect(reads, [processing.id]);

    final navigator = Navigator.of(
      tester.element(find.byType(BackButton)),
      rootNavigator: true,
    );
    final cover = MaterialPageRoute<void>(
      builder: (_) => const Scaffold(body: Text('Cover')),
    );
    unawaited(navigator.push<void>(cover));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 4));
    expect(cover.isCurrent, isTrue);
    expect(reads, [processing.id]);

    navigator.pop();
    await tester.pumpAndSettle();
    expect(find.text('Processing'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(reads, [processing.id, processing.id]);
    expect(find.text('Processed'), findsOneWidget);
  });

  testWidgets('uncovering the detail restarts an interrupted initial load', (
    tester,
  ) async {
    final entry = makeEntry('one');
    final inFlight = Completer<Entry>();
    var reads = 0;
    final repo = FakeEntryRepository()
      ..onList = (_) async {
        return [entry];
      }
      ..onGet = (_) => ++reads == 1 ? inFlight.future : Future.value(entry);

    await tester.pumpWidget(journalApp(repo));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Entry one'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(reads, 1);

    final navigator = Navigator.of(tester.element(find.byType(BackButton)));
    unawaited(
      navigator.push<void>(
        MaterialPageRoute(builder: (_) => const Scaffold(body: Text('Cover'))),
      ),
    );
    await tester.pumpAndSettle();
    expect(reads, 1);

    navigator.pop();
    await tester.pumpAndSettle();
    expect(reads, 2);
    expect(find.text('Processed'), findsOneWidget);

    inFlight.complete(makeEntry('one', content: 'Stale initial result'));
    await tester.pump();
    expect(
      tester.widget<SelectableText>(find.byType(SelectableText)).data,
      entry.content.value,
    );
  });

  testWidgets('returning from a missing entry refreshes the list', (
    tester,
  ) async {
    final entry = makeEntry('one');
    var removed = false;
    final repo = FakeEntryRepository()
      ..onList = (_) async {
        return [if (!removed) entry];
      }
      ..onGet = (_) async => throw JournalFailure.notFound;

    await tester.pumpWidget(journalApp(repo));
    await tester.pumpAndSettle();
    removed = true;
    await tester.tap(find.text('Entry one'));
    await tester.pumpAndSettle();
    expect(find.text('Entry not found.'), findsOneWidget);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('No entries'), findsOneWidget);
  });

  testWidgets('a failed deletion keeps the entry open and allows retry', (
    tester,
  ) async {
    final entry = makeEntry('one');
    final deletedIds = <String>[];
    var deleted = false;
    final repo = FakeEntryRepository()
      ..onList = (_) async {
        return [if (!deleted) entry];
      }
      ..onGet = (_) async {
        return entry;
      }
      ..onDelete = (id) async {
        deletedIds.add(id);
        if (deletedIds.length == 1) throw JournalFailure.unavailable;
        deleted = true;
      };

    await tester.pumpWidget(journalApp(repo));
    await tester.pumpAndSettle();
    await tester.tap(find.text(entry.content.value));
    await tester.pumpAndSettle();

    final deleteAction = find.byTooltip('Delete');
    final confirmDelete = find.widgetWithText(FilledButton, 'Delete');
    await tester.tap(deleteAction);
    await tester.pumpAndSettle();
    await tester.tap(confirmDelete);
    await tester.pumpAndSettle();

    expect(deletedIds, [entry.id]);
    expect(find.text('The journal request failed.'), findsOneWidget);
    final detail = tester.widget<SelectableText>(find.byType(SelectableText));
    expect(detail.data, entry.content.value);

    await tester.tap(deleteAction);
    await tester.pumpAndSettle();
    await tester.tap(confirmDelete);
    await tester.pumpAndSettle();

    expect(deletedIds, [entry.id, entry.id]);
    expect(find.text('No entries'), findsOneWidget);
    expect(find.byType(SelectableText), findsNothing);
  });

  testWidgets('keeps the deleted entry out of the list if refresh fails', (
    tester,
  ) async {
    final deleted = makeEntry('deleted');
    final remaining = makeEntry('remaining');
    final refresh = Completer<List<Entry>>();
    final offsets = <int>[];
    final repo = FakeEntryRepository()
      ..onList = (page) async {
        offsets.add(page.offset);
        return switch (offsets.length) {
          1 => [deleted, remaining],
          2 => refresh.future,
          _ => [remaining],
        };
      }
      ..onGet = (_) async {
        return deleted;
      }
      ..onDelete = (id) async {
        expect(id, deleted.id);
      };

    await tester.pumpWidget(journalApp(repo));
    await tester.pumpAndSettle();
    await tester.tap(find.text(deleted.content.value));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(offsets, [0, 0]);
    expect(find.byType(SelectableText), findsNothing);
    expect(find.text(deleted.content.value), findsNothing);
    expect(find.text(remaining.content.value), findsOneWidget);

    refresh.completeError(JournalFailure.unavailable);
    await tester.pumpAndSettle();

    expect(offsets, [0, 0]);
    expect(find.text('The journal request failed.'), findsOneWidget);
    expect(find.text(deleted.content.value), findsNothing);
    expect(find.text(remaining.content.value), findsOneWidget);

    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(offsets, [0, 0, 0]);
    expect(find.text(deleted.content.value), findsNothing);
    expect(find.text(remaining.content.value), findsOneWidget);
  });

  testWidgets('Back stays on detail while confirmed deletion is pending', (
    tester,
  ) async {
    final entry = makeEntry('one');
    final deletion = Completer<void>();
    var deleteCalls = 0;
    final repo = FakeEntryRepository()
      ..onList = (_) async {
        return [if (!deletion.isCompleted) entry];
      }
      ..onGet = (_) async {
        return entry;
      }
      ..onDelete = (_) {
        deleteCalls++;
        return deletion.future;
      };
    await tester.pumpWidget(journalApp(repo));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Entry one'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(deleteCalls, 1);

    final detail = tester.element(find.byType(SelectableText));
    final detailRoute = ModalRoute.of(detail)!;
    await tester.tap(find.byType(BackButton));
    await tester.pump();
    expect(detailRoute.isCurrent, isTrue);

    deletion.complete();
    await tester.pumpAndSettle();
    expect(find.text('No entries'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('late deletion removes detail without dismissing the cover', (
    tester,
  ) async {
    final entry = makeEntry('one');
    final deletion = Completer<void>();
    final deletedIds = <String>[];
    final listOffsets = <int>[];
    final repo = FakeEntryRepository()
      ..onList = (page) async {
        listOffsets.add(page.offset);
        return [if (!deletion.isCompleted) entry];
      }
      ..onGet = (_) async {
        return entry;
      }
      ..onDelete = (id) {
        deletedIds.add(id);
        return deletion.future;
      };
    await tester.pumpWidget(journalApp(repo));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Entry one'));
    await tester.pumpAndSettle();
    final detailRoute = ModalRoute.of(tester.element(find.byType(BackButton)))!;
    final navigator = detailRoute.navigator!;
    expect(detailRoute.isCurrent, isTrue);
    expect(listOffsets, [0]);

    await tester.tap(find.byTooltip('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(deletedIds, [entry.id]);

    final coveringRoute = MaterialPageRoute<void>(
      builder: (_) => const Scaffold(body: Text('Next screen')),
    );
    unawaited(navigator.push<void>(coveringRoute));
    await tester.pumpAndSettle();
    expect(detailRoute.isActive, isTrue);
    expect(detailRoute.isCurrent, isFalse);
    expect(coveringRoute.isCurrent, isTrue);

    deletion.complete();
    await tester.pumpAndSettle();
    expect(find.text('Next screen'), findsOneWidget);
    expect(coveringRoute.isCurrent, isTrue);
    expect(detailRoute.isActive, isFalse);

    navigator.pop();
    await tester.pumpAndSettle();
    expect(listOffsets, [0, 0]);
    expect(find.text('No entries'), findsOneWidget);
    expect(find.byType(SelectableText), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a retry conflict during the detail exit starts no reload', (
    tester,
  ) async {
    final entry = makeEntry('one', status: EntryStatus.failed);
    final retry = Completer<void>();
    var reads = 0;
    var retries = 0;
    final repo = FakeEntryRepository()
      ..onList = (_) async {
        return [entry];
      }
      ..onGet = (_) async {
        reads++;
        return entry;
      }
      ..onRetry = (_) {
        retries++;
        return retry.future;
      };
    await tester.pumpWidget(journalApp(repo));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Entry one'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Retry processing'));
    await tester.pump();
    expect(retries, 1);

    final detail = tester.element(find.byType(SelectableText));
    final detailRoute = ModalRoute.of(detail)!;
    await tester.tap(find.byType(BackButton));
    await tester.pump();
    expect(detailRoute.isCurrent, isFalse);
    expect(detail.mounted, isTrue);
    retry.completeError(JournalFailure.conflict);
    await tester.pump();
    expect(reads, 1);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Entry one'));
    await tester.pumpAndSettle();
    expect(reads, 2);
    expect(find.text('Retry processing'), findsOneWidget);
  });

  for (final reloadStarted in [false, true]) {
    final coveredDuring = reloadStarted ? 'conflict reload' : 'retry request';
    testWidgets('a root route covers detail during the $coveredDuring', (
      tester,
    ) async {
      final failed = makeEntry('one', status: EntryStatus.failed);
      final stale = makeEntry('one', content: 'Stale content', version: 2);
      final fresh = makeEntry('one', content: 'Fresh content', version: 3);
      final retry = Completer<void>();
      final interruptedReload = Completer<Entry>();
      final resumedReload = Completer<Entry>();
      final reads = <String>[];
      final retries = <String>[];
      final repo = FakeEntryRepository()
        ..onList = (_) async {
          return [failed];
        }
        ..onGet = (id) {
          reads.add(id);
          if (reads.length == 1) return Future.value(failed);
          if (reloadStarted && reads.length == 2) {
            return interruptedReload.future;
          }
          return resumedReload.future;
        }
        ..onRetry = (id) {
          retries.add(id);
          return retry.future;
        };

      await tester.pumpWidget(journalApp(repo));
      await tester.pumpAndSettle();
      await tester.tap(find.text(failed.content.value));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Retry processing'));
      await tester.pump();
      expect(retries, [failed.id]);
      expect(reads, [failed.id]);

      if (reloadStarted) {
        retry.completeError(JournalFailure.conflict);
        await tester.pump();
        expect(reads, [failed.id, failed.id]);
      }

      final navigator = Navigator.of(
        tester.element(find.byType(SelectableText)),
        rootNavigator: true,
      );
      unawaited(
        navigator.push<void>(
          MaterialPageRoute(
            builder: (_) => const Scaffold(body: Text('Cover')),
          ),
        ),
      );
      // Resolve before the next build can pause detail polling.
      if (reloadStarted) {
        interruptedReload.complete(stale);
      } else {
        retry.completeError(JournalFailure.conflict);
      }
      final readsWhileCovered = reloadStarted ? 2 : 1;
      await tester.idle();
      expect(reads, List.filled(readsWhileCovered, failed.id));
      await tester.pumpAndSettle();
      expect(find.text('Cover'), findsOneWidget);
      expect(reads, List.filled(readsWhileCovered, failed.id));

      navigator.pop();
      await tester.pumpAndSettle();
      expect(reads, List.filled(readsWhileCovered + 1, failed.id));
      expect(find.text('Retry processing'), findsOneWidget);
      expect(
        tester.widget<SelectableText>(find.byType(SelectableText)).data,
        failed.content.value,
      );

      resumedReload.complete(fresh);
      await tester.pumpAndSettle();
      expect(find.text('Processed'), findsOneWidget);
      expect(
        tester.widget<SelectableText>(find.byType(SelectableText)).data,
        fresh.content.value,
      );
    });
  }

  testWidgets('localizes journal labels in Russian', (tester) async {
    final repo = FakeEntryRepository()..onList = (_) async => [];
    await tester.pumpWidget(journalApp(repo, locale: const Locale('ru')));
    await tester.pumpAndSettle();
    expect(find.text('Нет записей'), findsOneWidget);
    expect(find.byTooltip('Новая запись'), findsOneWidget);
  });
}
