import 'package:flutter_test/flutter_test.dart';
import 'package:mindgraph/core/errors/failure.dart';
import 'package:mindgraph/core/network/dio_client.dart';
import 'package:mindgraph/features/cognition/application/cognition_actions.dart';
import 'package:mindgraph/features/cognition/domain/thought.dart';

import 'fixtures.dart';

void main() {
  test('maps reversed UTF-16 selections to rune offsets including emoji', () {
    final emoji = SourceSpan.fromSelection(entry, 3, 1)!;
    expect((emoji.start, emoji.end, emoji.entryVersion), (1, 2, 4));
    final throughEnd = SourceSpan.fromSelection(entry, 1, 4)!;
    expect((throughEnd.start, throughEnd.end), (1, 3));

    for (final (start, end) in [(0, 2), (2, 4), (3, 3), (-1, 3), (0, 5)]) {
      expect(SourceSpan.fromSelection(entry, start, end), isNull);
    }
    expect(SourceSpan.fromSelection(entry, 3, 4)?.start, 2);
  });

  test('counts the code points inside a joined emoji separately', () {
    const source = EntrySource(
      id: 'e',
      text: 'a👩‍💻b',
      version: 4,
      processingStatus: EntryProcessingStatus.processed,
    );

    final emoji = SourceSpan.fromSelection(source, 1, 6)!;
    expect((emoji.start, emoji.end), (1, 4));

    final laptop = SourceSpan.fromSelection(source, 4, 6)!;
    expect((laptop.start, laptop.end), (3, 4));
  });

  test(
    'highlights only valid source spans for the same entry version',
    () async {
      final thought = await repository(
        (_, _, {body}) async => thoughtJson,
      ).get('t');
      expect(entry.excerptFor(thought), '😀');
      for (final (id, text, version) in [
        ('e', 'a😀b', 5),
        ('another', 'a😀b', 4),
        ('e', 'a', 4),
      ]) {
        final source = EntrySource(
          id: id,
          text: text,
          version: version,
          processingStatus: EntryProcessingStatus.processed,
        );
        expect(source.excerptFor(thought), isNull);
      }

      final manual = await repository(
        (_, _, {body}) async => {...thoughtJson, 'origin': 'manual'},
      ).get('t');
      expect(entry.excerptFor(manual), isNull);
      expect(entry.excerptFor(manual, manualSourceVerified: true), '😀');
    },
  );

  test('rejects a stale entry before submitting offsets', () async {
    final actions = CognitionActions(repository((method, path, {body}) async {
      expect(method, HttpMethod.get);
      expect(path, '/entries/e');
      return {...sourceJson, 'version': 5};
    }));
    await expectLater(create(actions), throwsA(CognitionFailure.sourceChanged));
  });

  test('rejects invalid code point ranges before reading the entry', () async {
    final actions = CognitionActions(repository((_, _, {body}) async {
      fail('Invalid source ranges must be rejected before making a request');
    }));

    for (final (start, end) in [(-1, 2), (2, 1), (2, 2), (1, 4)]) {
      await expectLater(
        actions.create(
          entry: entry,
          source: SourceSpan(
            start: start,
            end: end,
            entryVersion: entry.version,
          ),
          title: 'Title',
          content: 'Content',
          type: ThoughtType.idea,
        ),
        throwsA(Failure.invalidRequest),
        reason: 'Source range [$start, $end) is invalid for ${entry.text}',
      );
    }
  });

  test('maps a create conflict to a stale source error', () async {
    var posts = 0;
    final actions = CognitionActions(repository((method, path, {body}) async {
      if (method == HttpMethod.get) return sourceJson;
      posts++;
      expect(method, HttpMethod.post);
      throw Failure.conflict;
    }));
    await expectLater(create(actions), throwsA(CognitionFailure.sourceChanged));
    expect(posts, 1);
  });

  test('rechecks the source after a create validation rejection', () async {
    for (final (changes, expectedFailure) in [
      ({'content': 'a', 'version': 5}, CognitionFailure.sourceChanged),
      ({'content': 'a'}, CognitionFailure.sourceChanged),
      ({'version': 5}, CognitionFailure.sourceChanged),
      (<String, Object>{}, Failure.invalidRequest),
    ]) {
      final requests = <(HttpMethod, String)>[];
      final actions = CognitionActions(repository((method, path, {body}) async {
        requests.add((method, path));
        return switch ((method, path)) {
          (HttpMethod.get, '/entries/e') =>
            requests.length == 1 ? sourceJson : {...sourceJson, ...changes},
          (HttpMethod.post, '/entries/e/thoughts') =>
            throw Failure.invalidRequest,
          _ => fail('Unexpected request: $method $path'),
        };
      }));

      await expectLater(create(actions), throwsA(expectedFailure));
      expect(requests, [
        (HttpMethod.get, '/entries/e'),
        (HttpMethod.post, '/entries/e/thoughts'),
        (HttpMethod.get, '/entries/e'),
      ]);
    }
  });

  test('rejects offsets when only the source text changed', () async {
    final actions = CognitionActions(
      repository((method, path, {body}) async {
        expect((method, path), (HttpMethod.get, '/entries/e'));
        return {...sourceJson, 'content': 'edited source'};
      }),
    );

    await expectLater(create(actions), throwsA(CognitionFailure.sourceChanged));
  });

  test(
    'a create race leaves the saved source unverified across clients',
    () async {
      final saved = {
        ...thoughtJson,
        'origin': 'manual',
        'entry_version': 5,
      };
      var posts = 0;
      final repo = repository((method, path, {body}) async {
        switch ((method, path)) {
          case (HttpMethod.get, '/entries/e'):
            return posts == 0
                ? sourceJson
                : {...sourceJson, 'content': 'aXb', 'version': 5};
          case (HttpMethod.get, '/entries/e/thoughts'):
            return [saved];
          case (HttpMethod.post, '/entries/e/thoughts'):
            posts++;
            return saved;
          default:
            fail('Unexpected request: $method $path');
        }
      });
      final actions = CognitionActions(repo);
      await expectLater(
        create(actions),
        throwsA(CognitionFailure.savedAgainstNewVersion),
      );
      for (final client in [actions, CognitionActions(repo)]) {
        final refreshed = await client.browse('e');
        final thought = refreshed.thoughts.single;
        expect(thought.id, 't');
        expect(thought.source.entryVersion, refreshed.source.version);
        expect(refreshed.verifiedManualSourceIds, isEmpty);
        expect(refreshed.source.excerptFor(thought), isNull);
      }
      expect(posts, 1);
    },
  );

  test('a matching version alone does not verify a changed span', () async {
    final saved = {...thoughtJson, 'origin': 'manual', 'source_end': 3};
    final actions = CognitionActions(
      repository((method, path, {body}) async {
        return switch ((method, path)) {
          (HttpMethod.get, '/entries/e') => sourceJson,
          (HttpMethod.get, '/entries/e/thoughts') => [saved],
          (HttpMethod.post, '/entries/e/thoughts') => saved,
          _ => fail('Unexpected request: $method $path'),
        };
      }),
    );
    await expectLater(
      create(actions),
      throwsA(CognitionFailure.savedWithUnverifiedSource),
    );
    expect((await actions.browse('e')).verifiedManualSourceIds, isEmpty);
  });

  test('validates patch and search before making requests', () async {
    final actions = CognitionActions(repository((_, _, {body}) async {
      fail('Invalid requests must be rejected before reaching the data source');
    }));
    for (final patch in [
      const ThoughtChanges(),
      const ThoughtChanges(title: '   '),
      const ThoughtChanges(importance: double.nan),
    ]) {
      await expectLater(
        actions.update('t', patch),
        throwsA(Failure.invalidRequest),
      );
    }
    await expectLater(actions.search('   '), throwsA(Failure.invalidRequest));
    await expectLater(
      actions.search('query', limit: 101),
      throwsA(Failure.invalidRequest),
    );
    await expectLater(
      actions.search('query', limit: 0),
      throwsA(Failure.invalidRequest),
    );
  });
}
