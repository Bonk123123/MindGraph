import 'package:mindgraph/features/journal/domain/entry.dart';
import 'package:mindgraph/features/journal/domain/entry_repository.dart';

Entry makeEntry(
  String id, {
  EntryStatus status = EntryStatus.processed,
  int version = 1,
  String? content,
  DateTime? updatedAt,
}) => Entry(
  id: id,
  content: EntryContent(content ?? 'Entry $id'),
  status: status,
  version: version,
  createdAt: DateTime.utc(2026, 1, 1),
  updatedAt: updatedAt ?? DateTime.utc(2026, 1, 1),
);

class FakeEntryRepository implements EntryRepository {
  Future<List<Entry>> Function(EntryPageRequest)? onList;
  Future<Entry> Function(String)? onGet;
  Future<Entry> Function(EntryContent)? onCreate;
  Future<Entry> Function(String, EntryContent)? onUpdate;
  Future<void> Function(String)? onDelete;
  Future<void> Function(String)? onRetry;

  @override
  Future<List<Entry>> list(EntryPageRequest page) => onList!(page);

  @override
  Future<Entry> get(String id) => onGet!(id);

  @override
  Future<Entry> create(EntryContent content) => onCreate!(content);

  @override
  Future<Entry> update(String id, EntryContent content) =>
      onUpdate!(id, content);

  @override
  Future<void> delete(String id) => onDelete!(id);

  @override
  Future<void> retry(String id) => onRetry!(id);
}
