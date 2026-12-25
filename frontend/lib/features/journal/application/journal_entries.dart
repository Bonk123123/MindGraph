import '../domain/entry.dart';
import '../domain/entry_repository.dart';

final class JournalEntries {
  const JournalEntries(this._repository);

  final EntryRepository _repository;

  Future<List<Entry>> list({int limit = 50, int offset = 0}) =>
      _repository.list(EntryPageRequest(limit: limit, offset: offset));

  Future<Entry> get(String id) => _repository.get(id);

  Future<Entry> create(String draft) async =>
      _repository.create(EntryContent(draft));

  Future<Entry> update(String id, String draft) async =>
      _repository.update(id, EntryContent(draft));

  Future<void> delete(String id) => _repository.delete(id);

  Future<void> retry(String id) => _repository.retry(id);
}
