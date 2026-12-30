import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/cognition/domain/cognition_repository.dart';
import '../../features/cognition/domain/thought.dart';
import '../di/identity_providers.dart';
import 'refresh.dart';

/// A write can outlive the route that started it. Keep the entry controller
/// available until the result arrives, including if the user reopens it.
CognitionRepository observeThoughtWrites(
  Ref ref,
  CognitionRepository repository,
) {
  final container = ref.container;
  final owner = ref.watch(
    sessionControllerProvider.select((state) => state.sessionId),
  );
  var disposed = false;
  ref.onDispose(() => disposed = true);

  Future<T> confirm<T>(Future<T> Function() write) async {
    final pending = ref.keepAlive();
    try {
      final result = await write();
      if (!disposed &&
          owner != null &&
          identical(
            owner,
            container.read(sessionControllerProvider).sessionId,
          )) {
        container.read(refreshInsightsProvider)();
      }
      return result;
    } finally {
      pending.close();
    }
  }

  return _ThoughtWrites(repository, confirm);
}

final class _ThoughtWrites implements CognitionRepository {
  const _ThoughtWrites(this._repository, this._confirm);

  final CognitionRepository _repository;
  final Future<T> Function<T>(Future<T> Function() write) _confirm;

  @override
  Future<Thought> create(
    String entryId, {
    required String title,
    required String content,
    required ThoughtType type,
    required SourceSpan source,
  }) => _confirm(
    () => _repository.create(
      entryId,
      title: title,
      content: content,
      type: type,
      source: source,
    ),
  );

  @override
  Future<Thought> update(String id, ThoughtChanges changes) =>
      _confirm(() => _repository.update(id, changes));

  @override
  Future<void> delete(String id) => _confirm(() => _repository.delete(id));

  @override
  Future<EntrySource> readSource(String entryId) =>
      _repository.readSource(entryId);

  @override
  Future<List<Thought>> list(String entryId) => _repository.list(entryId);

  @override
  Future<Thought> get(String id) => _repository.get(id);

  @override
  Future<List<SearchHit>> search(String query, SearchMode mode, int limit) =>
      _repository.search(query, mode, limit);
}
