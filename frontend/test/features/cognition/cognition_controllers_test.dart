import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mindgraph/core/errors/failure.dart';
import 'package:mindgraph/core/network/dio_client.dart';
import 'package:mindgraph/features/cognition/application/cognition_actions.dart';
import 'package:mindgraph/features/cognition/domain/thought.dart';
import 'package:mindgraph/features/cognition/presentation/cognition_controllers.dart';

import 'fixtures.dart';

void main() {
  test(
    'a pending edit blocks another write and keeps the loaded list',
    () async {
      final patch = Completer<Object?>();
      final writes = <HttpMethod>[];
      var listRequests = 0;
      final controller = EntryThoughtsController(
        CognitionActions(
          repository((method, path, {body}) async {
            switch ((method, path)) {
              case (HttpMethod.get, '/entries/e'):
                return sourceJson;
              case (HttpMethod.get, '/entries/e/thoughts'):
                listRequests++;
                return [
                  thoughtJson,
                  {...thoughtJson, 'id': 'other'},
                ];
              case (HttpMethod.patch, '/thoughts/t'):
                writes.add(method);
                expect(body, {'title': 'Edited'});
                return patch.future;
              default:
                fail('Unexpected request: $method $path');
            }
          }),
        ),
        'e',
      );
      addTearDown(controller.dispose);
      late AsyncValue<EntryThoughts> state;
      controller.addListener((value) => state = value);
      await controller.refresh();

      final editing = controller.update(
        't',
        const ThoughtChanges(title: 'Edited'),
      );
      await expectLater(controller.delete('other'), throwsA(Failure.conflict));
      await controller.refresh();
      expect(listRequests, 1);
      expect(state.requireValue.thoughts.map((thought) => thought.title), [
        'Title',
        'Title',
      ]);

      patch.complete({...thoughtJson, 'title': 'Edited'});
      await editing;
      expect(
        state.requireValue.thoughts.map(
          (thought) => (thought.id, thought.title),
        ),
        [('t', 'Edited'), ('other', 'Title')],
      );
      expect(writes, [HttpMethod.patch]);
    },
  );

  test('a failed edit keeps the loaded thought and allows retry', () async {
    var patchAttempts = 0;
    final controller = EntryThoughtsController(
      CognitionActions(repository((method, path, {body}) async {
        switch ((method, path)) {
          case (HttpMethod.get, '/entries/e'):
            return sourceJson;
          case (HttpMethod.get, '/entries/e/thoughts'):
            return [thoughtJson];
          case (HttpMethod.patch, '/thoughts/t'):
            expect(body, {'title': 'Edited'});
            if (++patchAttempts == 1) throw Failure.offline;
            return {...thoughtJson, 'title': 'Edited'};
          default:
            fail('Unexpected request: $method $path');
        }
      })),
      'e',
    );
    addTearDown(controller.dispose);
    late AsyncValue<EntryThoughts> state;
    controller.addListener((value) => state = value);
    await controller.refresh();
    const edit = ThoughtChanges(title: 'Edited');
    await expectLater(controller.update('t', edit), throwsA(Failure.offline));
    expect(state.requireValue.thoughts.single.title, 'Title');

    await controller.update('t', edit);
    expect(patchAttempts, 2);
    expect(state.requireValue.thoughts.single.title, 'Edited');
  });

  test(
    'entry loads, reviews, and removes only after a successful delete',
    () async {
      var rejectDelete = true;
      final controller = EntryThoughtsController(
        CognitionActions(repository((method, path, {body}) async {
          if (path == '/entries/e') return sourceJson;
          if (method == HttpMethod.get) return [thoughtJson];
          if (method == HttpMethod.patch) {
            expect(body, {'review_status': 'accepted'});
            return {...thoughtJson, 'review_status': 'accepted'};
          }
          expect(method, HttpMethod.delete);
          if (rejectDelete) throw Failure.offline;
          return null;
        })),
        'e',
      );
      addTearDown(controller.dispose);
      late AsyncValue<EntryThoughts> state;
      controller.addListener((value) => state = value);

      await controller.refresh();
      expect(state.requireValue.source.version, 4);
      await controller.update(
        't',
        const ThoughtChanges(reviewStatus: ReviewStatus.accepted),
      );
      expect(
        state.requireValue.thoughts.single.reviewStatus,
        ReviewStatus.accepted,
      );
      await expectLater(controller.delete('t'), throwsA(Failure.offline));
      expect(state.requireValue.thoughts.single.id, 't');
      rejectDelete = false;
      await controller.delete('t');
      expect(state.requireValue.thoughts, isEmpty);
    },
  );

  test(
    'a late entry refresh cannot restore an older source and list',
    () async {
      final olderSource = Completer<Object?>();
      var sourceRequests = 0;
      var listRequests = 0;
      final controller = EntryThoughtsController(
        CognitionActions(
          repository((method, path, {body}) async {
            expect(method, HttpMethod.get);
            if (path == '/entries/e/thoughts') {
              return ++listRequests == 1 ? [] : [thoughtJson];
            }
            expect(path, '/entries/e');
            if (++sourceRequests == 1) return olderSource.future;
            return {...sourceJson, 'version': 5, 'status': 'failed'};
          }),
        ),
        'e',
      );
      addTearDown(controller.dispose);
      late AsyncValue<EntryThoughts> state;
      controller.addListener((value) => state = value);

      final olderRefresh = controller.refresh();
      await controller.refresh();
      expect(state.requireValue.source.version, 5);
      expect(
        state.requireValue.source.processingStatus,
        EntryProcessingStatus.failed,
      );
      expect(state.requireValue.thoughts, isEmpty);

      olderSource.complete({...sourceJson, 'status': 'pending'});
      await olderRefresh;
      expect(state.requireValue.source.version, 5);
      expect(
        state.requireValue.source.processingStatus,
        EntryProcessingStatus.failed,
      );
      expect(state.requireValue.thoughts, isEmpty);
    },
  );

  test(
    'a refreshed entry rejects a selection from the previous version',
    () async {
      final requests = <(HttpMethod, String)>[];
      final controller = EntryThoughtsController(
        CognitionActions(
          repository((method, path, {body}) async {
            requests.add((method, path));
            if (path == '/entries/e/thoughts') return [];
            return {...sourceJson, 'version': 5};
          }),
        ),
        'e',
      );
      addTearDown(controller.dispose);
      late AsyncValue<EntryThoughts> state;
      controller.addListener((value) => state = value);
      await controller.refresh();
      expect(state.requireValue.source.version, 5);

      await expectLater(
        controller.create(
          entry,
          SourceSpan.fromSelection(entry, 1, 3)!,
          'Title',
          'Content',
          ThoughtType.idea,
        ),
        throwsA(CognitionFailure.sourceChanged),
      );
      expect(state.requireValue.source.version, 5);
      expect(state.requireValue.thoughts, isEmpty);
      expect(requests, [
        (HttpMethod.get, '/entries/e'),
        (HttpMethod.get, '/entries/e/thoughts'),
      ]);
    },
  );

  test(
    'late search successes and failures cannot replace newer results',
    () async {
      final first = Completer<Object?>();
      final second = Completer<Object?>();
      final third = Completer<Object?>();
      final controller = ThoughtSearchController(
        CognitionActions(repository((_, _, {body}) {
          return switch (body!['query']) {
            'first' => first.future,
            'second' => second.future,
            _ => third.future,
          };
        })),
      );
      addTearDown(controller.dispose);
      AsyncValue<List<SearchHit>>? state;
      controller.addListener((value) => state = value);

      final olderSuccess = controller.submit('first', SearchMode.hybrid);
      final olderError = controller.submit('second', SearchMode.hybrid);
      final latest = controller.submit('third', SearchMode.text);
      third.complete([]);
      await latest;
      second.completeError(Failure.serviceUnavailable);
      await olderError;
      expect(state?.requireValue, isEmpty);
      first.complete([{'thought': thoughtJson, 'similarity': 1}]);
      await olderSuccess;
      expect(state?.requireValue, isEmpty);
    },
  );

  test('hybrid failure surfaces and text mode can recover', () async {
    final controller = ThoughtSearchController(
      CognitionActions(repository((_, _, {body}) async {
        final mode = body?['mode'];
        if (mode == 'hybrid') throw Failure.serviceUnavailable;
        expect(mode, 'text');
        return [{'thought': thoughtJson, 'similarity': null}];
      })),
    );
    addTearDown(controller.dispose);
    AsyncValue<List<SearchHit>>? state;
    controller.addListener((value) => state = value);
    await controller.submit('query', SearchMode.hybrid);
    expect(state?.asError?.error, Failure.serviceUnavailable);
    await controller.submit('query', SearchMode.text);
    expect(state?.requireValue.single.thought.id, 't');
  });

  test('clearing search suppresses an in-flight response', () async {
    final response = Completer<Object?>();
    final controller = ThoughtSearchController(
      CognitionActions(repository((_, _, {body}) => response.future)),
    );
    addTearDown(controller.dispose);
    AsyncValue<List<SearchHit>>? state;
    controller.addListener((value) => state = value);
    final pending = controller.submit('test', SearchMode.hybrid);
    controller.clear();
    expect(state, isNull);
    response.complete([{'thought': thoughtJson, 'similarity': 1}]);
    await pending;
    expect(state, isNull);
  });
}
