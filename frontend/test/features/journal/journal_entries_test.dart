import 'package:flutter_test/flutter_test.dart';
import 'package:mindgraph/features/journal/application/journal_entries.dart';
import 'package:mindgraph/features/journal/domain/entry.dart';
import 'package:mindgraph/features/journal/domain/entry_repository.dart';

import 'fake_entry_repository.dart';

void main() {
  test('matches Go whitespace and preserves the original text', () {
    expect(
      () => EntryContent(' \t\u0085\u00a0\u200a\u3000\n'),
      throwsA(InvalidEntryContent.blank),
    );
    expect(EntryContent('\ufeff').value, '\ufeff');
    expect(EntryContent('  hello\n').value, '  hello\n');
    expect(
      () => EntryContent('valid\u0000'),
      throwsA(InvalidEntryContent.containsNul),
    );
  });

  test('counts Unicode code points, including supplementary characters', () {
    final text = '😀' * 20000;
    expect(EntryContent(text).value, text);
    expect(
      () => EntryContent('${text}a'),
      throwsA(InvalidEntryContent.tooLong),
    );
  });

  test('counts combining marks as separate code points', () {
    final text = 'e\u0301' * 10000;
    expect(EntryContent(text).value, text);
    expect(
      () => EntryContent('$text\u0301'),
      throwsA(InvalidEntryContent.tooLong),
    );
  });

  test(
    'validates pagination boundaries and forwards the default request',
    () async {
      expect(() => EntryPageRequest(limit: 0), throwsRangeError);
      expect(() => EntryPageRequest(limit: 101), throwsRangeError);
      expect(() => EntryPageRequest(offset: -1), throwsRangeError);
      expect(EntryPageRequest(limit: 1).limit, 1);
      expect(EntryPageRequest(limit: 100).limit, 100);
      final repo = FakeEntryRepository()
        ..onList = (page) async {
          expect((page.limit, page.offset), (50, 0));
          return [];
        };
      expect(await JournalEntries(repo).list(), isEmpty);
    },
  );

  test('rejects invalid pagination before calling the repository', () {
    final repo = FakeEntryRepository()
      ..onList = (_) async {
        fail('Invalid pagination reached the repository');
      };
    final entries = JournalEntries(repo);

    expect(() => entries.list(limit: 0), throwsRangeError);
    expect(() => entries.list(limit: 101), throwsRangeError);
    expect(() => entries.list(offset: -1), throwsRangeError);
  });

  test(
    'validates before writes and sends identical edits to the server',
    () async {
      final existing = makeEntry('one', content: '  draft ');
      final repo = FakeEntryRepository();
      final entries = JournalEntries(repo);
      await expectLater(
        entries.create(' '),
        throwsA(InvalidEntryContent.blank),
      );
      await expectLater(
        entries.update('one', '\u0000'),
        throwsA(InvalidEntryContent.containsNul),
      );
      repo
        ..onCreate = (content) async {
          expect(content, existing.content);
          return existing;
        }
        ..onUpdate = (id, content) async {
          expect(id, existing.id);
          expect(content, existing.content);
          return existing;
        };
      expect(await entries.create('  draft '), same(existing));
      expect(await entries.update('one', '  draft '), same(existing));
    },
  );
}
