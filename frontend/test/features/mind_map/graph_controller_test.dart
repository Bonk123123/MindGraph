import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mindgraph/app/di/mind_map_providers.dart';
import 'package:mindgraph/core/errors/failure.dart';
import 'package:mindgraph/core/network/dio_client.dart';
import 'package:mindgraph/features/mind_map/application/manage_graph.dart';
import 'package:mindgraph/features/mind_map/presentation/graph_controller.dart';

import 'fixtures.dart';

void main() {
  late GraphApi api;
  late GraphController controller;

  setUp(() async {
    api = GraphApi();
    controller = GraphController(ManageGraph(api.repository));
    await pumpEventQueue();
    controller.select('a');
    api.requests.clear();
  });

  tearDown(() => controller.dispose());

  test(
    'keeps confirmed pins during a write and adopts the entire response',
    () async {
      final pending = Completer<Object?>();
      api.respond = (_) => pending.future;
      final save = controller.pin('a', 20, 40);
      expect(controller.state.busy, isTrue);
      expect(
        controller.state.snapshot.requireValue.placements['a']!.pinned,
        isFalse,
      );
      await controller.unpin('b');
      await controller.refresh();
      expect(api.requests, hasLength(1));
      pending.complete(graphJson(x: 21, pinned: true, includeRelation: false));
      await save;
      final snapshot = controller.state.snapshot.requireValue;
      expect(snapshot.placements['a']!.x, 21);
      expect(snapshot.placements['a']!.pinned, isTrue);
      expect(snapshot.placements['b']!.pinned, isTrue);
      expect(snapshot.graph.edges, hasLength(1));
      expect(controller.state.selectedId, 'a');
      expect(controller.state.busy, isFalse);
    },
  );

  test(
    'background refresh waits for a pin and combines repeated requests',
    () async {
      final saved = Completer<Object?>();
      api.respond = (request) async {
        if (request.method == HttpMethod.put) return saved.future;
        return graphJson(x: 21, pinned: true, includeRelation: false);
      };
      final pin = controller.pin('a', 20, 40);
      controller.requestRefresh();
      controller.requestRefresh();
      expect(api.requests.map((r) => r.method), [HttpMethod.put]);
      saved.complete(graphJson(x: 21, pinned: true));
      await pin;
      await pumpEventQueue();
      expect(api.requests.map((r) => r.method), [
        HttpMethod.put,
        HttpMethod.get,
      ]);
      expect(controller.state.selectedId, 'a');
      expect(controller.state.snapshot.requireValue.placements['a']!.x, 21);
      expect(controller.state.snapshot.requireValue.graph.edges, hasLength(1));
    },
  );

  test('rejected drag and unpin retain the last confirmed placement', () async {
    final before = controller.state.snapshot.requireValue;
    api.respond = (_) async => throw Failure.invalidRequest;
    await controller.pin('a', 40, 50);
    expect(controller.state.snapshot.requireValue, same(before));
    expect(controller.state.failure, GraphFailure.invalid);
    await controller.unpin('b');
    expect(
      controller.state.snapshot.requireValue.placements['b']!.pinned,
      isTrue,
    );
    expect(controller.state.busy, isFalse);
    expect(api.requests.last.body, {
      'positions': [
        {'id': 'b', 'pinned': false},
      ],
    });
  });

  test(
    'a lost save response triggers a read to confirm the actual pin',
    () async {
      api.respond = (request) async {
        if (request.method == HttpMethod.put) throw Failure.timeout;
        return graphJson(x: 30, pinned: true);
      };
      await controller.pin('a', 30, 0);
      expect(api.requests.map((r) => r.method), [
        HttpMethod.put,
        HttpMethod.get,
      ]);
      expect(
        controller.state.snapshot.requireValue.placements['a']!.pinned,
        isTrue,
      );
      expect(controller.state.failure, GraphFailure.unavailable);
    },
  );

  test('a timed-out unpin waits for the server layout', () async {
    api.respond = (_) async => graphJson(pinned: true);
    await controller.refresh();
    api.requests.clear();
    final before = controller.state.snapshot.requireValue;
    expect(before.placements['a']!.pinned, isTrue);
    final layout = Completer<Object?>();
    api.respond = (request) async {
      if (request.method == HttpMethod.put) throw Failure.timeout;
      return layout.future;
    };

    final save = controller.unpin('a');
    await pumpEventQueue();
    expect(api.requests.map((r) => r.path), ['/graph/positions', '/graph']);
    expect(controller.state.busy, isTrue);
    expect(controller.state.snapshot.requireValue, same(before));

    layout.complete(graphJson(x: -45, pinned: false));
    await save;
    final placements = controller.state.snapshot.requireValue.placements;
    expect(placements['a'], (x: -45.0, y: 0.0, pinned: false));
    expect(placements['b'], before.placements['b']);
    expect(controller.state.busy, isFalse);
    expect(controller.state.failure, GraphFailure.unavailable);
  });

  test(
    'a missing node during a save clears selection after reconciliation',
    () async {
      api.respond = (request) async {
        if (request.method == HttpMethod.put) throw Failure.notFound;
        return {'nodes': null, 'edges': null};
      };
      await controller.pin('a', 20, 40);
      expect(api.requests.map((r) => r.path), ['/graph/positions', '/graph']);
      expect(controller.state.snapshot.requireValue.placements, isEmpty);
      expect(controller.state.selectedId, isNull);
      expect(controller.state.failure, GraphFailure.missing);
      expect(controller.state.busy, isFalse);
    },
  );

  test('an incomplete save response requires a fresh graph read', () async {
    api.respond = (request) async => request.method == HttpMethod.put
        ? {'nodes': []}
        : graphJson(x: 12, pinned: true);
    await controller.pin('a', 20, 40);
    expect(api.requests.map((r) => r.method), [HttpMethod.put, HttpMethod.get]);
    expect(controller.state.snapshot.requireValue.placements['a'], (
      x: 12.0,
      y: 0.0,
      pinned: true,
    ));
    expect(controller.state.failure, GraphFailure.unavailable);
    expect(controller.state.busy, isFalse);
  });

  test('failed reconciliation hides uncertain pins and allows retry', () async {
    api.respond = (_) async => throw Failure.offline;
    await controller.unpin('b');
    expect(controller.state.snapshot.hasValue, isFalse);
    expect(controller.state.snapshot.error, GraphFailure.unavailable);
    expect(controller.state.busy, isFalse);
    api.respond = (_) async => graphJson();
    await controller.refresh();
    expect(controller.state.snapshot.hasValue, isTrue);
    expect(controller.state.failure, isNull);
  });

  test('conflict is visible and does not replace the graph', () async {
    final before = controller.state.snapshot.requireValue;
    api.respond = (_) async => throw Failure.conflict;
    await controller.createRelation('b', 'a', 0.1);
    expect(controller.state.failure, GraphFailure.conflict);
    expect(controller.state.snapshot.requireValue, same(before));
    expect(api.requests.single.method, HttpMethod.post);
  });

  test('all relation mutations reload and replace the graph', () async {
    var weight = -1.0;
    var deleted = false;
    api.respond = (request) async => switch (request.method) {
      HttpMethod.get => graphJson(includeRelation: !deleted, weight: weight),
      HttpMethod.delete => null,
      _ => relationJson(similarity: weight),
    };
    await controller.createRelation('a', 'b', -1);
    expect(controller.state.snapshot.requireValue.graph.edges.last.weight, -1);
    weight = 1;
    await controller.updateRelation('r', 1);
    expect(controller.state.snapshot.requireValue.graph.edges.last.weight, 1);
    deleted = true;
    await controller.deleteRelation('r');
    expect(api.requests.map((r) => r.method), [
      HttpMethod.post,
      HttpMethod.get,
      HttpMethod.patch,
      HttpMethod.get,
      HttpMethod.delete,
      HttpMethod.get,
    ]);
    expect(controller.state.snapshot.requireValue.graph.edges, hasLength(1));
    expect(controller.state.selectedId, 'a');
  });

  test(
    'a failed refresh after a committed edit cannot show stale edges',
    () async {
      var offline = true;
      api.respond = (request) async {
        if (request.method == HttpMethod.delete) return null;
        if (offline) throw Failure.offline;
        return graphJson(includeRelation: false);
      };
      await controller.deleteRelation('r');
      expect(controller.state.snapshot.error, GraphFailure.unavailable);
      expect(controller.state.snapshot.hasValue, isFalse);
      expect(controller.state.busy, isFalse);
      offline = false;
      await controller.refresh();
      expect(controller.state.snapshot.requireValue.graph.edges, hasLength(1));
      expect(controller.state.snapshot.hasError, isFalse);
      expect(controller.state.failure, isNull);
      expect(api.requests.map((r) => r.method), [
        HttpMethod.delete,
        HttpMethod.get,
        HttpMethod.get,
      ]);
    },
  );

  test('refresh drops selection if the selected node disappears', () async {
    api.respond = (_) async => {'nodes': null, 'edges': null};
    await controller.refresh();
    expect(controller.state.selectedId, isNull);
    expect(controller.state.snapshot.requireValue.graph.nodes, isEmpty);
  });

  test('a new snapshot supersedes a pending relation list', () async {
    final oldList = Completer<Object?>();
    var reads = 0;
    api.respond = (request) async {
      if (request.path == '/graph') return graphJson(includeRelation: false);
      if (request.method == HttpMethod.delete) return null;
      reads++;
      return reads == 1 ? oldList.future : [];
    };
    final container = ProviderContainer(
      overrides: [
        graphRepositoryProvider.overrideWith((ref) => api.repository),
      ],
    );
    addTearDown(container.dispose);
    final graph = container.listen(graphControllerProvider, (_, _) {});
    await pumpEventQueue();
    final list = container.listen(thoughtRelationsProvider('a'), (_, _) {});
    await pumpEventQueue();
    expect(list.read().isLoading, isTrue);
    await container.read(graphControllerProvider.notifier).deleteRelation('r');
    await pumpEventQueue();
    expect(graph.read().snapshot.requireValue.graph.edges, hasLength(1));
    expect(reads, 2);
    expect(list.read().requireValue, isEmpty);
    oldList.complete([relationJson()]);
    await pumpEventQueue();
    expect(list.read().requireValue, isEmpty);
  });
}
