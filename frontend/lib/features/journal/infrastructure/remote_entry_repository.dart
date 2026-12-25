import '../../../core/errors/failure.dart';
import '../application/journal_failure.dart';
import '../domain/entry.dart';
import '../domain/entry_repository.dart';
import 'entry_data_source.dart';
import 'entry_dto.dart';

final class RemoteEntryRepository implements EntryRepository {
  const RemoteEntryRepository(this._source);

  final EntryDataSource _source;

  @override
  Future<List<Entry>> list(EntryPageRequest page) => _translate(() async {
    final json = await _source.list(limit: page.limit, offset: page.offset);
    if (json is! List<Object?>) {
      throw const FormatException('Invalid entry list');
    }
    return json.map(_entry).toList(growable: false);
  });

  @override
  Future<Entry> get(String id) =>
      _translate(() async => _entry(await _source.get(id), expectedId: id));

  @override
  Future<Entry> create(EntryContent content) =>
      _translate(() async => _entry(await _source.create(content.value)));

  @override
  Future<Entry> update(String id, EntryContent content) => _translate(
    () async => _entry(await _source.update(id, content.value), expectedId: id),
  );

  @override
  Future<void> delete(String id) => _translate(() async {
    await _source.delete(id);
  });

  @override
  Future<void> retry(String id) => _translate(() async {
    if (await _source.retry(id) case {'status': 'pending'}) return;
    throw const FormatException('Invalid retry response');
  });

  Entry _entry(Object? json, {String? expectedId}) {
    final entry = EntryDto.fromJson(json).toDomain();
    if (expectedId != null && entry.id != expectedId) {
      throw const FormatException('Invalid entry id');
    }
    return entry;
  }

  Future<T> _translate<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on Failure catch (failure) {
      throw switch (failure) {
        Failure.cancelled => JournalFailure.cancelled,
        Failure.unauthorized || Failure.forbidden => JournalFailure.unauthorized,
        Failure.notFound => JournalFailure.notFound,
        Failure.conflict => JournalFailure.conflict,
        Failure.invalidRequest => JournalFailure.invalidRequest,
        Failure.unexpectedResponse => JournalFailure.unexpectedResponse,
        _ => JournalFailure.unavailable,
      };
    } on FormatException {
      throw JournalFailure.unexpectedResponse;
    } on InvalidEntryContent {
      throw JournalFailure.unexpectedResponse;
    }
  }
}
