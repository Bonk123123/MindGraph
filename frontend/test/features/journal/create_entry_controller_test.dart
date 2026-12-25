import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mindgraph/features/journal/application/journal_entries.dart';
import 'package:mindgraph/features/journal/application/journal_failure.dart';
import 'package:mindgraph/features/journal/domain/entry.dart';
import 'package:mindgraph/features/journal/presentation/create_entry_controller.dart';

import 'fake_entry_repository.dart';

void main() {
  test('blocks duplicate creates while submitting and allows retry', () async {
    const draft = '  Keep my draft\n';
    final firstAttempt = Completer<Entry>();
    final submitted = <String>[];
    final created = makeEntry(
      'one',
      content: draft,
      status: EntryStatus.pending,
    );
    final repo = FakeEntryRepository()
      ..onCreate = (content) async {
        submitted.add(content.value);
        if (submitted.length == 1) return firstAttempt.future;
        return created;
      };
    final controller = CreateEntryController(JournalEntries(repo));
    addTearDown(controller.dispose);
    late CreateEntryState state;
    controller.addListener((value) => state = value);

    final submission = controller.submit(draft);
    expect(state.submitting, isTrue);
    expect(await controller.submit('duplicate'), isNull);
    expect(submitted, [draft]);

    firstAttempt.completeError(JournalFailure.unavailable);
    expect(await submission, isNull);
    expect(state.submitting, isFalse);
    expect(state.failure, JournalFailure.unavailable);

    expect(await controller.submit(draft), same(created));
    expect(submitted, [draft, draft]);
    expect(state.submitting, isFalse);
    expect(state.failure, isNull);
  });
}
