import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mindgraph/features/journal/application/journal_entries.dart';
import 'package:mindgraph/features/journal/application/journal_failure.dart';
import 'package:mindgraph/features/journal/domain/entry.dart';
import 'package:mindgraph/features/journal/presentation/entry_detail_controller.dart';

import 'fake_entry_repository.dart';

void main() {
  const interval = Duration(seconds: 2);

  testWidgets('polls pending and processing and stops at processed', (
    tester,
  ) async {
    final reads = <String>[];
    final firstPoll = Completer<Entry>();
    final secondPoll = Completer<Entry>();
    final repo = FakeEntryRepository()
      ..onGet = (id) {
        reads.add(id);
        return switch (reads.length) {
          1 => Future.value(makeEntry(id, status: EntryStatus.pending)),
          2 => firstPoll.future,
          3 => secondPoll.future,
          _ => throw StateError('Unexpected poll'),
        };
      };
    final controller = EntryDetailController(JournalEntries(repo), 'one');
    late EntryDetailState state;
    controller.addListener((value) => state = value);
    addTearDown(controller.dispose);

    await controller.refresh();
    expect(state.entry?.status, EntryStatus.pending);
    await tester.pump(interval - const Duration(milliseconds: 1));
    expect(reads, ['one']);
    await tester.pump(const Duration(milliseconds: 1));
    expect(reads, ['one', 'one']);
    expect(state.entry?.status, EntryStatus.pending);

    // A slow GET must finish before the next polling interval starts.
    await tester.pump(interval);
    expect(reads, ['one', 'one']);
    firstPoll.complete(makeEntry('one', status: EntryStatus.processing));
    await tester.pump();
    expect(state.entry?.status, EntryStatus.processing);

    await tester.pump(interval);
    expect(reads, ['one', 'one', 'one']);
    secondPoll.complete(makeEntry('one', status: EntryStatus.processed));
    await tester.pump();
    expect(state.entry?.status, EntryStatus.processed);
    await tester.pump(interval * 2);
    expect(reads, ['one', 'one', 'one']);
  });

  for (final status in [EntryStatus.failed, EntryStatus.outdated]) {
    testWidgets('polling stops when processing becomes ${status.name}', (
      tester,
    ) async {
      final processing = makeEntry('one', status: EntryStatus.processing);
      final terminal = processing.withStatus(status);
      final reads = <String>[];
      final repo = FakeEntryRepository()
        ..onGet = (id) async {
          reads.add(id);
          return reads.length == 1 ? processing : terminal;
        };
      final controller = EntryDetailController(JournalEntries(repo), 'one');
      addTearDown(controller.dispose);
      late EntryDetailState state;
      controller.addListener((value) => state = value);

      await controller.refresh();
      expect(state.entry, same(processing));
      await tester.pump(interval);
      expect(state.entry, same(terminal));
      expect(state.failure, isNull);

      await tester.pump(interval * 2);
      expect(reads, ['one', 'one']);
    });
  }

  testWidgets('resumes polling after an outage and stops when unauthorized', (
    tester,
  ) async {
    final pending = makeEntry('one', status: EntryStatus.pending);
    final processing = pending.withStatus(EntryStatus.processing);
    var reads = 0;
    final repo = FakeEntryRepository()
      ..onGet = (_) async {
        return switch (++reads) {
          1 => pending,
          2 => throw JournalFailure.unavailable,
          3 => processing,
          4 => throw JournalFailure.unauthorized,
          _ => throw StateError('Unexpected poll'),
        };
      };
    final controller = EntryDetailController(JournalEntries(repo), 'one');
    addTearDown(controller.dispose);
    late EntryDetailState state;
    controller.addListener((value) => state = value);

    await controller.refresh();
    await tester.pump(interval);
    expect(state.entry, same(pending));
    expect(state.failure, JournalFailure.unavailable);

    await tester.pump(interval);
    expect(state.entry, same(processing));
    expect(state.failure, isNull);

    await tester.pump(interval);
    expect(state.entry, same(processing));
    expect(state.failure, JournalFailure.unauthorized);
    await tester.pump(interval * 2);
    expect(reads, 4);
  });

  testWidgets('a missing entry clears the detail and stops polling', (
    tester,
  ) async {
    final pending = makeEntry('one', status: EntryStatus.pending);
    final reads = <String>[];
    final repo = FakeEntryRepository()
      ..onGet = (id) async {
        reads.add(id);
        if (reads.length == 1) return pending;
        throw JournalFailure.notFound;
      };
    final controller = EntryDetailController(JournalEntries(repo), 'one');
    addTearDown(controller.dispose);
    late EntryDetailState state;
    controller.addListener((value) => state = value);

    await controller.refresh();
    expect(state.entry, same(pending));

    await tester.pump(interval);
    expect(reads, ['one', 'one']);
    expect(state.entry, isNull);
    expect(state.failure, JournalFailure.notFound);

    await tester.pump(interval * 2);
    expect(reads, ['one', 'one']);
  });

  testWidgets(
    'an edit supersedes an old GET and blocks a second write',
    (tester) async {
      final oldPoll = Completer<Entry>();
      final update = Completer<Entry>();
      var reads = 0;
      var writes = 0;
      final repo = FakeEntryRepository()
        ..onGet = (id) async {
          reads++;
          if (reads == 2) return oldPoll.future;
          return makeEntry(id, status: EntryStatus.pending);
        }
        ..onUpdate = (id, content) {
          writes++;
          return update.future;
        };
      final controller = EntryDetailController(JournalEntries(repo), 'one');
      late EntryDetailState state;
      controller.addListener((value) => state = value);
      addTearDown(controller.dispose);

      await controller.refresh();
      await tester.pump(interval);
      expect(reads, 2);
      final save = controller.update('new');
      expect(await controller.update('duplicate'), isFalse);
      oldPoll.complete(makeEntry('one', status: EntryStatus.processed));
      await tester.pump();
      expect(state.busy, isTrue);
      expect(state.entry?.version, 1);
      expect(state.entry?.status, EntryStatus.pending);

      update.complete(
        makeEntry('one', version: 2, status: EntryStatus.pending),
      );
      expect(await save, isTrue);
      expect(writes, 1);
      expect(state.entry?.version, 2);
      expect(state.entry?.status, EntryStatus.pending);
      await tester.pump(interval);
      expect(reads, 3);
      expect(state.entry?.version, 2);
      controller.pausePolling();
    },
  );

  testWidgets(
    'retry conflict reloads, and an accepted retry resumes polling',
    (tester) async {
      var reads = 0;
      var retries = 0;
      final repo = FakeEntryRepository()
        ..onGet = (id) async {
          reads++;
          return makeEntry(
            id,
            status: reads < 3 ? EntryStatus.failed : EntryStatus.processed,
            version: reads == 1 ? 1 : 2,
          );
        }
        ..onRetry = (_) async {
          if (++retries == 1) throw JournalFailure.conflict;
        };
      final controller = EntryDetailController(JournalEntries(repo), 'one');
      late EntryDetailState state;
      controller.addListener((value) => state = value);
      addTearDown(controller.dispose);

      await controller.refresh();
      expect(await controller.retry(), isTrue);
      expect(state.entry?.version, 2);
      expect(state.entry?.status, EntryStatus.failed);
      expect(await controller.retry(), isTrue);
      expect(state.entry?.status, EntryStatus.pending);
      await tester.pump(interval);
      expect(state.entry?.status, EntryStatus.processed);
    },
  );

  for (final coverDuringReload in [false, true]) {
    final coveredAt = coverDuringReload ? 'reload' : 'retry';
    testWidgets('defers conflict reload when covered during $coveredAt', (
      tester,
    ) async {
      final failed = makeEntry('one', status: EntryStatus.failed);
      final current = makeEntry('one', version: 3);
      final retry = Completer<void>();
      final reload = Completer<Entry>();
      final reloadStarted = Completer<void>();
      var reads = 0;
      var routeIsCurrent = true;
      final repo = FakeEntryRepository()
        ..onGet = (_) async {
          if (++reads == 1) return failed;
          if (coverDuringReload && reads == 2) {
            reloadStarted.complete();
            return reload.future;
          }
          return current;
        }
        ..onRetry = (_) => retry.future;
      final controller = EntryDetailController(
        JournalEntries(repo),
        'one',
        isRouteCurrent: () => routeIsCurrent,
      );
      addTearDown(controller.dispose);
      late EntryDetailState state;
      controller.addListener((value) => state = value);

      await controller.refresh();
      final pending = controller.retry();
      if (coverDuringReload) {
        retry.completeError(JournalFailure.conflict);
        await reloadStarted.future;
        expect(await controller.retry(), isFalse);
      }

      // Navigator visibility changes before the next build calls pausePolling.
      routeIsCurrent = false;
      if (coverDuringReload) {
        reload.complete(makeEntry('one', version: 2));
      } else {
        retry.completeError(JournalFailure.conflict);
      }
      expect(await pending, isFalse);
      expect(reads, coverDuringReload ? 2 : 1);
      expect(state.entry, same(failed));

      controller.pausePolling();
      routeIsCurrent = true;
      controller.resumePolling();
      await tester.pump(const Duration(milliseconds: 1));
      expect(reads, coverDuringReload ? 3 : 2);
      expect(state.entry, same(current));
      expect(state.busy, isFalse);

      await tester.pump(interval * 2);
      expect(reads, coverDuringReload ? 3 : 2);
    });
  }

  test('a retry conflict after disposal does not reload the entry', () async {
    final retry = Completer<void>();
    var reads = 0;
    final repo = FakeEntryRepository()
      ..onGet = (id) async {
        reads++;
        return makeEntry(id, status: EntryStatus.failed);
      }
      ..onRetry = (_) => retry.future;
    final controller = EntryDetailController(JournalEntries(repo), 'one');
    await controller.refresh();
    final pending = controller.retry();
    controller.dispose();
    retry.completeError(JournalFailure.conflict);
    expect(await pending, isFalse);
    expect(reads, 1);
  });

  test('leaving during the retry reload discards its result', () async {
    final failed = makeEntry('one', status: EntryStatus.failed);
    final reload = Completer<Entry>();
    final reloadStarted = Completer<void>();
    final repo = FakeEntryRepository()
      ..onGet = (_) async {
        return failed;
      }
      ..onRetry = (_) async => throw JournalFailure.conflict;
    final controller = EntryDetailController(JournalEntries(repo), 'one');
    addTearDown(controller.dispose);
    final states = <EntryDetailState>[];
    controller.addListener(states.add);
    await controller.refresh();
    repo.onGet = (_) {
      reloadStarted.complete();
      return reload.future;
    };

    final retry = controller.retry();
    await reloadStarted.future;
    controller.leave();
    final stateCount = states.length;
    reload.complete(makeEntry('one', status: EntryStatus.processing));

    expect(await retry, isFalse);
    expect(states, hasLength(stateCount));
    expect(states.last.entry, same(failed));
  });

  testWidgets(
    'pause and disposal suppress stale reads and future polls',
    (tester) async {
      final poll = Completer<Entry>();
      var reads = 0;
      final repo = FakeEntryRepository()
        ..onGet = (id) async {
          if (++reads == 2) return poll.future;
          return makeEntry(id, status: EntryStatus.pending);
        };
      final controller = EntryDetailController(JournalEntries(repo), 'one');
      late EntryDetailState state;
      controller.addListener((value) => state = value);

      await controller.refresh();
      await tester.pump(interval);
      controller.pausePolling();
      poll.complete(makeEntry('one'));
      await tester.pump(interval);
      expect(state.entry?.status, EntryStatus.pending);
      expect(reads, 2);
      controller.resumePolling();
      controller.dispose();
      await tester.pump(interval);
      expect(reads, 2);
    },
  );
}
