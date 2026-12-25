import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/failure.dart';
import '../application/cognition_actions.dart';
import '../domain/thought.dart';

final class EntryThoughtsController
    extends StateNotifier<AsyncValue<EntryThoughts>> {
  EntryThoughtsController(this._actions, this.entryId)
    : super(const AsyncLoading());

  final CognitionActions _actions;
  final String entryId;
  int _load = 0;
  bool _mutating = false;

  Future<void> refresh() async {
    if (_mutating) return;
    final load = ++_load;
    state = const AsyncLoading();
    final result = await AsyncValue.guard(() => _actions.browse(entryId));
    if (mounted && load == _load) state = result;
  }

  Future<void> create(
    EntrySource entry,
    SourceSpan source,
    String title,
    String content,
    ThoughtType type,
  ) => _mutate((current) async {
    if (current.source.id != entry.id ||
        current.source.version != entry.version ||
        current.source.text != entry.text) {
      throw CognitionFailure.sourceChanged;
    }
    final thought = await _actions.create(
      entry: entry,
      source: source,
      title: title,
      content: content,
      type: type,
    );
    return (
      source: current.source,
      thoughts: [...current.thoughts, thought],
      verifiedManualSourceIds: {...current.verifiedManualSourceIds, thought.id},
    );
  });

  Future<void> update(String id, ThoughtChanges changes) =>
      _mutate((current) async {
        final updated = await _actions.update(id, changes);
        return (
          source: current.source,
          thoughts: [
            for (final thought in current.thoughts)
              if (thought.id == id) updated else thought,
          ],
          verifiedManualSourceIds: current.verifiedManualSourceIds,
        );
      });

  Future<void> delete(String id) => _mutate((current) async {
    await _actions.delete(id);
    return (
      source: current.source,
      thoughts: current.thoughts.where((thought) => thought.id != id).toList(),
      verifiedManualSourceIds: {...current.verifiedManualSourceIds}..remove(id),
    );
  });

  Future<void> _mutate(
    Future<EntryThoughts> Function(EntryThoughts current) change,
  ) async {
    if (!mounted) throw Failure.cancelled;
    final current = state.asData?.value;
    if (_mutating || current == null) throw Failure.conflict;

    _mutating = true;
    try {
      final next = await change(current);
      if (mounted) {
        state = AsyncData((
          source: next.source,
          thoughts: List<Thought>.unmodifiable(next.thoughts),
          verifiedManualSourceIds: Set<String>.unmodifiable(
            next.verifiedManualSourceIds,
          ),
        ));
      }
    } finally {
      _mutating = false;
    }
  }
}

final class ThoughtSearchController
    extends StateNotifier<AsyncValue<List<SearchHit>>?> {
  ThoughtSearchController(this._actions) : super(null);

  final CognitionActions _actions;
  int _request = 0;

  void clear() {
    _request++;
    state = null;
  }

  Future<void> submit(String query, SearchMode mode) async {
    final request = ++_request;
    if (query.trim().isEmpty) {
      state = null;
      return;
    }
    state = const AsyncLoading();
    final result = await AsyncValue.guard(
      () => _actions.search(query, mode: mode),
    );
    if (mounted && request == _request) state = result;
  }
}
