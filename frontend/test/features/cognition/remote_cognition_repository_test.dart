import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mindgraph/core/errors/failure.dart';
import 'package:mindgraph/core/network/dio_client.dart';
import 'package:mindgraph/features/cognition/application/cognition_actions.dart';
import 'package:mindgraph/features/cognition/domain/thought.dart';
import 'package:mindgraph/features/cognition/infrastructure/remote_cognition_repository.dart';

import 'fixtures.dart';

void main() {
  test('maps entry processing statuses from the entry response', () async {
    for (final (wire, expected) in const [
      ('pending', EntryProcessingStatus.pending),
      ('processing', EntryProcessingStatus.processing),
      ('processed', EntryProcessingStatus.processed),
      ('failed', EntryProcessingStatus.failed),
      ('outdated', EntryProcessingStatus.outdated),
    ]) {
      final repo = repository((method, path, {body}) async {
        expect((method, path, body), (HttpMethod.get, '/entries/e', null));
        return {...sourceJson, 'status': wire};
      });
      final source = await repo.readSource('e');
      expect(
        (source.id, source.text, source.version),
        (entry.id, entry.text, entry.version),
      );
      expect(source.processingStatus, expected);
    }
  });

  test('rejects missing and unrecognized processing statuses', () async {
    for (final payload in [
      {...sourceJson}..remove('status'),
      {...sourceJson, 'status': 'unknown'},
    ]) {
      final repo = repository((_, _, {body}) async => payload);
      await expectLater(
        repo.readSource('e'),
        throwsA(Failure.unexpectedResponse),
      );
    }
  });

  test('decodes the list payload and all thought fields', () async {
    final repo = repository((method, path, {body}) async {
      expect(
        (method, path, body),
        (HttpMethod.get, '/entries/e/thoughts', null),
      );
      return [thoughtJson];
    });
    final thought = (await repo.list('e')).single;
    expect(thought.id, 't');
    expect(thought.entryId, 'e');
    expect(thought.title, 'Title');
    expect(thought.content, 'Content');
    expect(thought.origin, ThoughtOrigin.ai);
    expect(thought.type, ThoughtType.idea);
    expect(thought.reviewStatus, ReviewStatus.pending);
    expect(thought.importance, 1.0);
    expect(
      (thought.source.start, thought.source.end, thought.source.entryVersion),
      (1, 2, 4),
    );
    expect(thought.createdAt, DateTime.utc(2026, 1, 2, 3, 4, 5));
    expect(thought.updatedAt, DateTime.utc(2026, 1, 2, 4, 5, 6));
  });

  test(
    'create sends only the accepted fields and reads the returned thought',
    () async {
      final actions = CognitionActions(repository((method, path, {body}) async {
        if (method == HttpMethod.get) return sourceJson;
        expect((method, path), (HttpMethod.post, '/entries/e/thoughts'));
        expect(body, {
          'title': 'Title',
          'content': 'Content',
          'type': 'idea',
          'source_start': 1,
          'source_end': 2,
        });
        return {
          ...thoughtJson,
          'origin': 'manual',
          'review_status': 'accepted',
        };
      }));
      final thought = await create(actions);
      expect(
        (thought.origin, thought.reviewStatus),
        (ThoughtOrigin.manual, ReviewStatus.accepted),
      );
    },
  );

  test(
    'patch sends a subset including zero and delete accepts an empty body',
    () async {
      final repo = repository((method, path, {body}) async {
        expect(path, '/thoughts/t');
        if (method == HttpMethod.delete) {
          expect(body, isNull);
          return null;
        }
        expect(method, HttpMethod.patch);
        expect(body, {'review_status': 'rejected', 'importance': 0.0});
        return {...thoughtJson, 'review_status': 'rejected', 'importance': 0};
      });
      final updated = await repo.update(
        't',
        const ThoughtChanges(
          reviewStatus: ReviewStatus.rejected,
          importance: 0,
        ),
      );
      expect(updated.reviewStatus, ReviewStatus.rejected);
      await repo.delete('t');
    },
  );

  test('HTTP 409 after a source read requires a fresh selection', () async {
    final requests = <(String, String)>[];
    final client = createDioClient(
      baseUrl: 'https://api.example.test',
      adapter: _CognitionAdapter((options, body) {
        final request = (options.method, options.uri.path);
        requests.add(request);
        switch (request) {
          case ('GET', '/entries/e'):
            expect(body, isNull);
            return ResponseBody.fromString(jsonEncode(sourceJson), 200);
          case ('POST', '/entries/e/thoughts'):
            expect(body, containsPair('source_start', 1));
            expect(body, containsPair('source_end', 2));
            return ResponseBody.fromString('entry version changed\n', 409);
          default:
            fail('Unexpected request: $request');
        }
      }),
    );
    addTearDown(client.close);
    final actions = CognitionActions(repository(client.request));

    await expectLater(create(actions), throwsA(CognitionFailure.sourceChanged));
    expect(requests, [('GET', '/entries/e'), ('POST', '/entries/e/thoughts')]);
  });

  test('HTTP 400 after the entry shrinks requires a fresh selection', () async {
    final requests = <(String, String)>[];
    final client = createDioClient(
      baseUrl: 'https://api.example.test',
      adapter: _CognitionAdapter((options, body) {
        final request = (options.method, options.uri.path);
        requests.add(request);
        switch (request) {
          case ('GET', '/entries/e'):
            final source = requests.length == 1
                ? sourceJson
                : {...sourceJson, 'content': 'a', 'version': 5};
            return ResponseBody.fromString(jsonEncode(source), 200);
          case ('POST', '/entries/e/thoughts'):
            expect(body, containsPair('source_end', 2));
            return ResponseBody.fromString('invalid thought payload\n', 400);
          default:
            fail('Unexpected request: $request');
        }
      }),
    );
    addTearDown(client.close);
    final actions = CognitionActions(repository(client.request));

    await expectLater(create(actions), throwsA(CognitionFailure.sourceChanged));
    expect(requests, [
      ('GET', '/entries/e'),
      ('POST', '/entries/e/thoughts'),
      ('GET', '/entries/e'),
    ]);
  });

  test('search preserves ranking and nullable numeric scores', () async {
    final actions = CognitionActions(repository((method, path, {body}) async {
      expect((method, path), (HttpMethod.post, '/search'));
      expect(body, {'query': 'example', 'mode': 'hybrid', 'limit': 20});
      return [
        {'thought': thoughtJson, 'similarity': 0.8},
        {'thought': {...thoughtJson, 'id': 'second'}, 'similarity': null},
      ];
    }));
    final hits = await actions.search(' example ');
    expect(hits.map((hit) => hit.thought.id), ['t', 'second']);
    expect(hits.map((hit) => hit.similarity), [0.8, null]);
  });

  test('search rejects a hit with a nonnumeric similarity', () async {
    final actions = CognitionActions(repository((method, path, {body}) async {
      expect((method, path), (HttpMethod.post, '/search'));
      return [
        {'thought': thoughtJson, 'similarity': '0.8'},
      ];
    }));

    await expectLater(
      actions.search('example'),
      throwsA(Failure.unexpectedResponse),
    );
  });

  test(
    'hybrid search surfaces an HTTP 502 and text search can still run',
    () async {
      final requests = <Object?>[];
      final client = createDioClient(
        baseUrl: 'https://api.example.test',
        adapter: _CognitionAdapter((options, body) {
          expect((options.method, options.uri.path), ('POST', '/search'));
          requests.add(body);
          if (body case {'mode': 'hybrid'}) {
            return ResponseBody.fromString('search embedding failed\n', 502);
          }
          return ResponseBody.fromString('[]', 200);
        }),
      );
      addTearDown(client.close);
      final actions = CognitionActions(
        RemoteCognitionRepository(CognitionDataSource(client.request)),
      );

      await expectLater(
        actions.search('example'),
        throwsA(Failure.serviceUnavailable),
      );
      expect(
        await actions.search('example', mode: SearchMode.text, limit: 1),
        isEmpty,
      );
      expect(requests, [
        {'query': 'example', 'mode': 'hybrid', 'limit': 20},
        {'query': 'example', 'mode': 'text', 'limit': 1},
      ]);
    },
  );

  test('malformed thought responses surface unexpectedResponse', () async {
    final repo = repository((method, path, {body}) async {
      expect((method, path), (HttpMethod.get, '/thoughts/t'));
      return {...thoughtJson, 'review_status': 'unknown'};
    });
    await expectLater(repo.get('t'), throwsA(Failure.unexpectedResponse));
  });
}

final class _CognitionAdapter implements HttpClientAdapter {
  _CognitionAdapter(this.respond);

  final ResponseBody Function(RequestOptions, Object?) respond;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final body = requestStream == null
        ? null
        : jsonDecode(await utf8.decoder.bind(requestStream).join());
    return respond(options, body);
  }

  @override
  void close({bool force = false}) {}
}
