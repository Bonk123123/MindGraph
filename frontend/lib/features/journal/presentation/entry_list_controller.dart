import 'dart:math' as math;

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
  bool _checkingProcessing = false;

  Future<void> refresh() => _load(reset: true);

  Future<void> refreshAfterDeletion(String id) =>
      _load(reset: true, deletedId: id);

  Future<void> loadMore() => _load(reset: false);

  Future<void> retry() => _load(reset: _retryReset);

  /// A confirmed POST is already part of the newest-first server order.
  void addCreated(Entry entry) {
    if (!mounted) return;
    if (state.entries.any((loaded) => loaded.id == entry.id)) {
      replaceEntry(entry);
      return;
    }
    _offset++;
    state = (
      entries: List.unmodifiable([entry, ...state.entries]),
      loading: state.loading,
      hasMore: state.hasMore,
      failure: state.failure,
    );
  }

  /// Update only unfinished entries, keeping the loaded pages and their offset.
  Future<void> refreshProcessing({required bool Function() isCurrent}) async {
    if (!mounted || state.loading || _checkingProcessing) return;
    final generation = _generation;
    bool current() => mounted && generation == _generation && isCurrent();
    _checkingProcessing = true;
    try {
      for (final entry in state.entries.where((e) => e.status.isProcessing)) {
        if (!current()) return;
        if (!state.entries.contains(entry)) continue;
        try {
          final latest = await _entries.get(entry.id);
          if (!current()) return;
          // A detail change or another refresh may have superseded this read.
          if (!state.entries.contains(entry)) continue;
          if (latest.status != entry.status ||
              _compareRevision(latest, entry) > 0) {
            replaceEntry(latest);
          }
        } on JournalFailure catch (failure) {
          if (current() && failure == JournalFailure.notFound) {
            await refreshAfterDeletion(entry.id);
            return;
          }
          // A failed read must not block other entries from completing.
          if (failure == JournalFailure.unauthorized ||
              failure == JournalFailure.cancelled) {
            return;
          }
        }
      }
    } finally {
      _checkingProcessing = false;
    }
  }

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
      // A confirmed creation can arrive while the first page is in flight.
      final added = currentEntries.keys
          .where((id) => !previousEntries.containsKey(id))
          .toSet();
      final entries = reset
          ? {for (final id in added) id: currentEntries[id]!}
          : currentEntries;
      for (final entry in page) {
        final loaded = entries[entry.id] ?? currentEntries[entry.id];
        if (loaded != null) {
          final revision = _compareRevision(entry, loaded);
          // A retry can change the status before its timestamp is known.
          final replacedDuringLoad = !identical(
            loaded,
            previousEntries[entry.id],
          );
          if (revision < 0 || (revision == 0 && replacedDuringLoad)) {
            entries[entry.id] = loaded;
            continue;
          }
        }
        entries[entry.id] = entry;
      }
      _offset = offset + page.length;
      if (added.isNotEmpty) {
        // A response that already includes the insert either contains that ID
        // on the first page or repeats previously loaded rows on later pages.
        final overlap = page
            .where(
              (entry) => offset == 0
                  ? added.contains(entry.id)
                  : previousEntries.containsKey(entry.id),
            )
            .length;
        _offset += math.max(0, added.length - overlap);
      }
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
