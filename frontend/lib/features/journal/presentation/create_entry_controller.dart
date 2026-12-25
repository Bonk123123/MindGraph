import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../application/journal_entries.dart';
import '../application/journal_failure.dart';
import '../domain/entry.dart';

typedef CreateEntryState = ({bool submitting, Object? failure});

final class CreateEntryController extends StateNotifier<CreateEntryState> {
  CreateEntryController(this._entries)
    : super((submitting: false, failure: null));

  final JournalEntries _entries;

  Future<Entry?> submit(String draft) async {
    if (!mounted || state.submitting) return null;
    state = (submitting: true, failure: null);
    try {
      final entry = await _entries.create(draft);
      if (!mounted) return null;
      state = (submitting: false, failure: null);
      return entry;
    } on InvalidEntryContent catch (failure) {
      if (mounted) state = (submitting: false, failure: failure);
    } on JournalFailure catch (failure) {
      if (mounted) state = (submitting: false, failure: failure);
    }
    return null;
  }
}
