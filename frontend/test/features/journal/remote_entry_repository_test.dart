import 'package:flutter_test/flutter_test.dart';
import 'package:mindgraph/core/errors/failure.dart';
import 'package:mindgraph/core/network/dio_client.dart';
import 'package:mindgraph/features/journal/application/journal_entries.dart';
import 'package:mindgraph/features/journal/application/journal_failure.dart';
import 'package:mindgraph/features/journal/domain/entry.dart';
import 'package:mindgraph/features/journal/infrastructure/entry_data_source.dart';
import 'package:mindgraph/features/journal/infrastructure/remote_entry_repository.dart';

void main() {
  test('uses the backend paths, query and JSON payloads', () async {
    final requests = <List<Object?>>[];
    final json = {
      'id': 'one',
      'content': 'entry',
      'status': 'outdated',
      'version': 3,
      'created_at': '2026-12-01T10:00:00Z',
      'updated_at': '2026-12-02T10:00:00Z',
    };
    final source = EntryDataSource((
      method,
      path, {
      body,
      queryParameters,
      cancelToken,
    }) async {
      requests.add([method, path, body, queryParameters]);
      return switch ((method, path)) {
        (HttpMethod.get, '/entries') => [json],
        (HttpMethod.post, '/entries/one/retry') => {'status': 'pending'},
        (HttpMethod.delete, _) => null,
        _ => json,
      };
    });
    final entries = JournalEntries(RemoteEntryRepository(source));

    final page = await entries.list(limit: 10, offset: 20);
    expect(page.single.status, EntryStatus.outdated);
    expect(page.single.version, 3);
    expect(page.single.updatedAt, DateTime.utc(2026, 12, 2, 10));
    await entries.get('one');
    await entries.create('entry');
    await entries.update('one', 'entry');
    await entries.delete('one');
    await entries.retry('one');
    expect(requests, [
      [HttpMethod.get, '/entries', null, {'limit': '10', 'offset': '20'}],
      [HttpMethod.get, '/entries/one', null, null],
      [HttpMethod.post, '/entries', {'content': 'entry'}, null],
      [HttpMethod.patch, '/entries/one', {'content': 'entry'}, null],
      [HttpMethod.delete, '/entries/one', null, null],
      [HttpMethod.post, '/entries/one/retry', null, null],
    ]);
  });

  test('returns the server version and pending status after an edit', () async {
    final original = {
      'id': 'one',
      'content': 'Original',
      'status': 'processed',
      'version': 3,
      'created_at': '2026-12-01T10:00:00Z',
      'updated_at': '2026-12-01T10:00:00Z',
    };
    final source = EntryDataSource((
      method,
      path, {
      body,
      queryParameters,
      cancelToken,
    }) async {
      if (method == HttpMethod.get) return original;
      expect(method, HttpMethod.patch);
      expect(body, {'content': 'Revised'});
      return {
        ...original,
        'content': 'Revised',
        'status': 'pending',
        'version': 4,
        'updated_at': '2026-12-02T10:00:00Z',
      };
    });
    final entries = JournalEntries(RemoteEntryRepository(source));

    final before = await entries.get('one');
    final after = await entries.update(before.id, 'Revised');
    expect(before.status, EntryStatus.processed);
    expect(after.id, before.id);
    expect(after.version, before.version + 1);
    expect(after.content.value, 'Revised');
    expect(after.status, EntryStatus.pending);
    expect(after.createdAt, before.createdAt);
    expect(after.updatedAt, DateTime.utc(2026, 12, 2, 10));
  });

  test('translates retry conflict and rejects malformed entries', () async {
    final source = EntryDataSource((
      method,
      path, {
      body,
      queryParameters,
      cancelToken,
    }) async {
      if (path.endsWith('/retry')) throw Failure.conflict;
      return {'id': 'one'};
    });
    final entries = JournalEntries(RemoteEntryRepository(source));
    await expectLater(entries.retry('one'), throwsA(JournalFailure.conflict));
    await expectLater(
      entries.get('one'),
      throwsA(JournalFailure.unexpectedResponse),
    );
  });
}
