import 'thought.dart';

abstract interface class CognitionRepository {
  Future<EntrySource> readSource(String entryId);
  Future<List<Thought>> list(String entryId);
  Future<Thought> get(String id);
  Future<Thought> create(
    String entryId, {
    required String title,
    required String content,
    required ThoughtType type,
    required SourceSpan source,
  });
  Future<Thought> update(String id, ThoughtChanges changes);
  Future<void> delete(String id);
  Future<List<SearchHit>> search(String query, SearchMode mode, int limit);
}
