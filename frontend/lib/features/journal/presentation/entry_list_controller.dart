import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../application/journal_entries.dart';
import '../application/journal_failure.dart';
import '../domain/entry.dart';

typedef EntryListState = ({
  List<Entry> entries,
  bool loading,
  bool hasMore,
  JournalFailure? failure,
});

final class EntryListController extends StateNotifier<EntryListState> {
  EntryListController(this._entries, {this.pageSize = 50})
    : super((entries: const [], loading: false, hasMore: true, failure: null));

  final JournalEntries _entries;
  final int pageSize;
  int _offset = 0;
  int _generation = 0;
  bool _retryReset = false;

  Future<void> refresh() => _load(reset: true);

  Future<void> refreshAfterDeletion(String id) =>
      _load(reset: true, deletedId: id);

  Future<void> loadMore() => _load(reset: false);

  Future<void> retry() => _load(reset: _retryReset);

  void replaceEntry(Entry entry) {
    final entries = state.entries.toList();
    final index = entries.indexWhere((loaded) => loaded.id == entry.id);
    if (index < 0) return;
    if (_compareRevision(entry, entries[index]) < 0) return;

    entries[index] = entry;
    state = (
      entries: List.unmodifiable(entries),
      loading: state.loading,
      hasMore: state.hasMore,
      failure: state.failure,
    );
  }

  int _compareRevision(Entry candidate, Entry current) {
    final version = candidate.version.compareTo(current.version);
    return version == 0
        ? candidate.updatedAt.compareTo(current.updatedAt)
        : version;
  }

  Future<void> _load({required bool reset, String? deletedId}) async {
    if (!mounted) return;
    if (!reset &&
        (state.loading ||
            !state.hasMore ||
            (state.failure != null && _retryReset))) {
      return;
    }
    final generation = ++_generation;
    final offset = reset ? 0 : _offset;
    final previous = state;
    state = (
      entries: deletedId == null
          ? previous.entries
          : List.unmodifiable(
              previous.entries.where((entry) => entry.id != deletedId),
            ),
      loading: true,
      hasMore: previous.hasMore,
      failure: null,
    );
    try {
      final page = await _entries.list(limit: pageSize, offset: offset);
      if (!mounted || generation != _generation) return;

      final previousEntries = <String, Entry>{
        for (final entry in previous.entries) entry.id: entry,
      };
      // Offset pages may overlap if another client inserts a newer entry.
      final currentEntries = <String, Entry>{
        for (final entry in state.entries) entry.id: entry,
      };
      final entries = reset ? <String, Entry>{} : currentEntries;
      for (final entry in page) {
        final loaded = entries[entry.id] ?? currentEntries[entry.id];
        if (loaded != null) {
          final revision = _compareRevision(entry, loaded);
          // A retry can change the status before its timestamp is known.
          final replacedDuringLoad =
              !identical(loaded, previousEntries[entry.id]);
          if (revision < 0 || (revision == 0 && replacedDuringLoad)) {
            entries[entry.id] = loaded;
            continue;
          }
        }
        entries[entry.id] = entry;
      }
      _offset = offset + page.length;
      state = (
        entries: List.unmodifiable(entries.values),
        loading: false,
        hasMore: page.length == pageSize,
        failure: null,
      );
    } on JournalFailure catch (failure) {
      if (!mounted || generation != _generation) return;
      _retryReset = reset;
      state = (
        entries: state.entries,
        loading: false,
        hasMore: previous.hasMore,
        failure: failure,
      );
    }
  }
}
