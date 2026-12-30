import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mindgraph/features/journal/application/journal_entries.dart';
import 'package:mindgraph/features/journal/application/journal_failure.dart';
import 'package:mindgraph/features/journal/domain/entry.dart';
import 'package:mindgraph/features/journal/presentation/entry_list_controller.dart';

import 'fake_entry_repository.dart';

void main() {
  for (final includesInsert in [false, true]) {
    test(
      'preserves a creation during a refresh (page includes insert: $includesInsert)',
      () async {
        final created = makeEntry('new', status: EntryStatus.pending);
        final first = makeEntry('first');
        final second = makeEntry('second');
        final page = Completer<List<Entry>>();
        final offsets = <int>[];
        final repo = FakeEntryRepository()
          ..onList = (request) {
            offsets.add(request.offset);
            return request.offset == 0 ? page.future : Future.value([]);
          };
        final controller = EntryListController(
          JournalEntries(repo),
          pageSize: 2,
        );
        addTearDown(controller.dispose);
        late EntryListState state;
        controller.addListener((value) => state = value);

        final loading = controller.refresh();
        controller.addCreated(created);
        expect(state.entries, [created]);
        page.complete(includesInsert ? [created, first] : [first, second]);
        await loading;
        expect(state.entries, [created, first, if (!includesInsert) second]);
        await controller.loadMore();
        expect(offsets, [0, includesInsert ? 2 : 3]);
      },
    );
  }

  test('a failed read does not block the following entry', () async {
    final first = makeEntry('one', status: EntryStatus.pending);
    final second = makeEntry('two', status: EntryStatus.processing);
    final repo = FakeEntryRepository()
      ..onList = (_) async {
        return [first, second];
      }
      ..onGet = (id) async {
        if (id == first.id) throw JournalFailure.unavailable;
        return second.withStatus(EntryStatus.processed);
      };
    final controller = EntryListController(JournalEntries(repo));
    addTearDown(controller.dispose);
    await controller.loadMore();
    await controller.refreshProcessing(isCurrent: () => true);
    expect(controller.state.entries.map((e) => e.status), [
      EntryStatus.pending,
      EntryStatus.processed,
    ]);
  });

  test('a pending status read cannot overwrite a newer edit', () async {
    final original = makeEntry('one', status: EntryStatus.pending);
    final edited = makeEntry('one', status: EntryStatus.pending, version: 2);
    final pending = Completer<Entry>();
    final repo = FakeEntryRepository()
      ..onList = (_) async {
        return [original];
      }
      ..onGet = (_) => pending.future;
    final controller = EntryListController(JournalEntries(repo));
    addTearDown(controller.dispose);
    late EntryListState state;
    controller.addListener((value) => state = value);
    await controller.loadMore();
    final reading = controller.refreshProcessing(isCurrent: () => true);
    controller.replaceEntry(edited);
    pending.complete(original.withStatus(EntryStatus.processed));
    await reading;
    expect(state.entries, [edited]);
  });

  test(
    'deduplicates overlap, advances by server count and stops at a short page',
    () async {
      final offsets = <int>[];
      final repo = FakeEntryRepository()
        ..onList = (page) async {
          expect(page.limit, 2);
          offsets.add(page.offset);
          return switch (page.offset) {
            0 => [makeEntry('3'), makeEntry('2')],
            2 => [makeEntry('2'), makeEntry('1')],
            4 => [],
            _ => throw StateError('Unexpected offset'),
          };
        };
      final controller = EntryListController(JournalEntries(repo), pageSize: 2);
      late EntryListState state;
      controller.addListener((value) => state = value);
      addTearDown(controller.dispose);

      await Future.wait([controller.loadMore(), controller.loadMore()]);
      await controller.loadMore();
      await controller.loadMore();
      await controller.loadMore();
      expect(offsets, [0, 2, 4]);
      expect(state.entries.map((entry) => entry.id), ['3', '2', '1']);
      expect(state.hasMore, isFalse);
    },
  );

  test('keeps detail updates when an overlapping page finishes', () async {
    final original = makeEntry('one');
    final edited = makeEntry('one', content: 'Edited', version: 2);
    final older = makeEntry('two');
    final nextPage = Completer<List<Entry>>();
    final offsets = <int>[];
    final repo = FakeEntryRepository()
      ..onList = (page) async {
        offsets.add(page.offset);
        return switch (page.offset) {
          0 => [original],
          1 => nextPage.future,
          2 => [older],
          _ => throw StateError('Unexpected offset'),
        };
      };
    final controller = EntryListController(JournalEntries(repo), pageSize: 1);
    addTearDown(controller.dispose);
    late EntryListState state;
    controller.addListener((value) => state = value);

    await controller.loadMore();
    final inFlight = controller.loadMore();
    controller.replaceEntry(edited);
    nextPage.complete([original]);
    await inFlight;
    await controller.loadMore();

    expect(state.entries, [edited, older]);
    expect(offsets, [0, 1, 2]);
  });

  test('keeps detail updates when a delayed refresh finishes', () async {
    final original = makeEntry('one');
    final edited = makeEntry(
      'one',
      content: 'Edited',
      status: EntryStatus.pending,
      version: 2,
    );
    final older = makeEntry('two');
    final newest = makeEntry('three');
    final firstPage = Completer<List<Entry>>();
    final offsets = <int>[];
    final repo = FakeEntryRepository()
      ..onList = (page) async {
        offsets.add(page.offset);
        return switch (offsets.length) {
          1 => [original, older],
          2 => firstPage.future,
          3 => [older],
          _ => throw StateError('Unexpected page request'),
        };
      };
    final controller = EntryListController(JournalEntries(repo), pageSize: 2);
    addTearDown(controller.dispose);
    late EntryListState state;
    controller.addListener((value) => state = value);

    await controller.loadMore();
    final inFlight = controller.refresh();
    controller.replaceEntry(edited);
    firstPage.complete([newest, original]);
    await inFlight;

    expect(state.entries, [newest, edited]);
    expect(state.hasMore, isTrue);

    await controller.loadMore();
    expect(state.entries, [newest, edited, older]);
    expect(state.hasMore, isFalse);
    expect(offsets, [0, 0, 2]);
  });

  test('keeps an accepted retry when an older refresh finishes', () async {
    final failed = makeEntry('one', status: EntryStatus.failed);
    final pending = failed.withStatus(EntryStatus.pending);
    final processed = failed.withStatus(EntryStatus.processed);
    final firstPage = Completer<List<Entry>>();
    var requests = 0;
    final repo = FakeEntryRepository()
      ..onList = (_) async {
        return switch (++requests) {
          1 => [failed],
          2 => firstPage.future,
          3 => [processed],
          _ => throw StateError('Unexpected page request'),
        };
      };
    final controller = EntryListController(JournalEntries(repo));
    addTearDown(controller.dispose);
    late EntryListState state;
    controller.addListener((value) => state = value);

    await controller.loadMore();
    final inFlight = controller.refresh();
    controller.replaceEntry(pending);
    firstPage.complete([failed]);
    await inFlight;
    expect(state.entries, [pending]);

    await controller.refresh();
    expect(state.entries, [processed]);
  });

  test('uses the server timestamp for same-version status changes', () async {
    final pending = makeEntry('one', status: EntryStatus.pending);
    final processing = makeEntry(
      'one',
      status: EntryStatus.processing,
      updatedAt: pending.updatedAt.add(const Duration(seconds: 1)),
    );
    final processed = makeEntry(
      'one',
      updatedAt: processing.updatedAt.add(const Duration(seconds: 1)),
    );
    final firstPage = Completer<List<Entry>>();
    var requests = 0;
    final repo = FakeEntryRepository()
      ..onList = (_) async {
        return switch (++requests) {
          1 => [pending],
          2 => firstPage.future,
          3 => [processing],
          _ => throw StateError('Unexpected page request'),
        };
      };
    final controller = EntryListController(JournalEntries(repo));
    addTearDown(controller.dispose);
    late EntryListState state;
    controller.addListener((value) => state = value);

    await controller.loadMore();
    final inFlight = controller.refresh();
    controller.replaceEntry(processing);
    firstPage.complete([processed]);
    await inFlight;
    expect(state.entries, [processed]);

    await controller.refresh();
    expect(state.entries, [processed]);
  });

  test('retries a failed next page without dropping loaded entries', () async {
    final first = makeEntry('newest');
    final second = makeEntry('older');
    final offsets = <int>[];
    final repo = FakeEntryRepository()
      ..onList = (page) async {
        offsets.add(page.offset);
        return switch (offsets.length) {
          1 => [first],
          2 => throw JournalFailure.unavailable,
          3 => [second],
          _ => throw StateError('Unexpected page request'),
        };
      };
    final controller = EntryListController(JournalEntries(repo), pageSize: 1);
    addTearDown(controller.dispose);
    late EntryListState state;
    controller.addListener((value) => state = value);

    await controller.loadMore();
    await controller.loadMore();
    expect(offsets, [0, 1]);
    expect(state.entries, [first]);
    expect(state.failure, JournalFailure.unavailable);
    expect(state.loading, isFalse);

    await controller.retry();
    expect(offsets, [0, 1, 1]);
    expect(state.entries, [first, second]);
    expect(state.failure, isNull);
  });

  test(
    'deletion supersedes a pending page and retries from the start',
    () async {
      final deleted = makeEntry('deleted');
      final remaining = makeEntry('remaining');
      final latePage = Completer<List<Entry>>();
      final offsets = <int>[];
      final repo = FakeEntryRepository()
        ..onList = (page) async {
          offsets.add(page.offset);
          return switch (offsets.length) {
            1 => [deleted, remaining],
            2 => latePage.future,
            3 => throw JournalFailure.unavailable,
            _ => [remaining],
          };
        };
      final controller = EntryListController(JournalEntries(repo), pageSize: 2);
      addTearDown(controller.dispose);
      late EntryListState state;
      controller.addListener((value) => state = value);

      await controller.loadMore();
      final inFlight = controller.loadMore();
      final refresh = controller.refreshAfterDeletion(deleted.id);
      expect(state.entries, [remaining]);
      await refresh;
      latePage.complete([deleted]);
      await inFlight;
      expect(state.entries, [remaining]);
      expect(state.failure, JournalFailure.unavailable);

      await controller.loadMore();
      expect(offsets, [0, 2, 0]);
      await controller.retry();
      expect(offsets, [0, 2, 0, 0]);
      expect(state.entries, [remaining]);
      expect(state.failure, isNull);
    },
  );

  test(
    'refresh supersedes an in-flight page and retries its own offset',
    () async {
      final latePage = Completer<List<Entry>>();
      final offsets = <int>[];
      final repo = FakeEntryRepository()
        ..onList = (page) async {
          offsets.add(page.offset);
          return switch (offsets.length) {
            1 => [makeEntry('old')],
            2 => latePage.future,
            3 => throw JournalFailure.unavailable,
            _ => [makeEntry('new')],
          };
        };
      final controller = EntryListController(JournalEntries(repo), pageSize: 1);
      late EntryListState state;
      controller.addListener((value) => state = value);
      addTearDown(controller.dispose);

      await controller.loadMore();
      final inFlight = controller.loadMore();
      await controller.refresh();
      latePage.complete([makeEntry('stale')]);
      await inFlight;
      expect(state.entries.single.id, 'old');
      expect(state.failure, JournalFailure.unavailable);
      await controller.retry();
      expect(offsets, [0, 1, 0, 0]);
      expect(state.entries.single.id, 'new');
    },
  );
}
