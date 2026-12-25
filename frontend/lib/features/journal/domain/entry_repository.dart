import 'entry.dart';

abstract interface class EntryRepository {
  Future<List<Entry>> list(EntryPageRequest page);
  Future<Entry> get(String id);
  Future<Entry> create(EntryContent content);
  Future<Entry> update(String id, EntryContent content);
  Future<void> delete(String id);
  Future<void> retry(String id);
}

final class EntryPageRequest {
  EntryPageRequest({this.limit = 50, this.offset = 0}) {
    if (limit < 1 || limit > 100) {
      throw RangeError.range(limit, 1, 100, 'limit');
    }
    if (offset < 0) throw RangeError.value(offset, 'offset');
  }

  final int limit;
  final int offset;
}
