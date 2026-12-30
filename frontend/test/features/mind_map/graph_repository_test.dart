import 'package:flutter_test/flutter_test.dart';
import 'package:mindgraph/core/network/dio_client.dart';
import 'package:mindgraph/features/mind_map/application/manage_graph.dart';
import 'package:mindgraph/features/mind_map/domain/graph.dart';
import 'package:mindgraph/features/mind_map/domain/relation.dart';

import 'fixtures.dart';

void main() {
  late GraphApi api;
  late ManageGraph graph;

  setUp(() {
    api = GraphApi();
    graph = ManageGraph(api.repository);
  });

  test('maps both kinds of nodes and edges with independent placements', () async {
    final snapshot = await graph.load();
    final nodes = snapshot.graph.nodes;
    expect(nodes['a']!.type, NodeType.thought);
    expect(nodes['a']!.content, 'Details');
    expect(nodes['a']!.importance, 0.5);
    expect(nodes['a']!.clusterIds, ['c']);
    expect(nodes['b']!.clusterIds, isEmpty);
    expect(nodes['c']!.type, NodeType.cluster);
    expect(snapshot.placements['c'], (x: 0.0, y: -100.0, pinned: false));
    expect(snapshot.placements['b']!.pinned, isTrue);
    final edges = snapshot.graph.edges;
    expect(edges.first.id, 'membership:c:a');
    expect(edges.first.type, EdgeType.membership);
    expect(edges.first.targetId, 'c');
    expect(edges.last.type, EdgeType.relation);
    expect(edges.last.sourceId, 'b');
    expect(edges.last.weight, -0.5);
    expect(api.requests.single.path, '/graph');
  });

  test('accepts null arrays and rejects malformed positions', () async {
    api.respond = (_) async => {'nodes': null, 'edges': null};
    final empty = await graph.load();
    expect(empty.graph.nodes, isEmpty);
    expect(empty.graph.edges, isEmpty);
    api.respond = (_) async => {'nodes': []};
    await expectLater(graph.load(), throwsA(GraphFailure.unavailable));
    api.respond = (_) async => graphJson(x: double.infinity);
    await expectLater(graph.load(), throwsA(GraphFailure.unavailable));
  });

  test('rejects duplicate node IDs instead of overwriting a placement', () async {
    final json = graphJson();
    final nodes = json['nodes']! as List<Object?>;
    api.respond = (_) async => {
      ...json,
      'nodes': [...nodes, nodes.first],
    };
    await expectLater(graph.load(), throwsA(GraphFailure.unavailable));
  });

  test('rejects a relation list containing an unrelated thought pair', () async {
    api.respond = (_) async => [
      relationJson(),
      {...relationJson(), 'id': 'other', 'target_id': 'd'},
    ];
    await expectLater(graph.listRelations('a'), throwsA(GraphFailure.unavailable));
  });

  test('sends one atomic position batch and maps the returned graph', () async {
    api.respond = (_) async => graphJson(x: 8, pinned: true);
    final result = await graph.savePositions([
      PositionChange.pin('a', 8, -3),
      PositionChange.unpin('c'),
    ]);
    expect(api.requests.single.method, HttpMethod.put);
    expect(api.requests.single.path, '/graph/positions');
    expect(api.requests.single.body, {
      'positions': [
        {'id': 'a', 'pinned': true, 'x': 8.0, 'y': -3.0},
        {'id': 'c', 'pinned': false},
      ],
    });
    expect(result.placements['a']!.x, 8);
    expect(result.placements['b']!.pinned, isTrue);
  });

  test('enforces finite coordinates and the batch size and uniqueness rules', () {
    expect(() => PositionChange.pin('a', double.nan, 0), throwsArgumentError);
    expect(() => PositionChange.pin('a', 0, double.infinity), throwsArgumentError);
    expect(() => PositionBatch([]), throwsArgumentError);
    expect(
      () => PositionBatch([PositionChange.unpin('a'), PositionChange.unpin('A')]),
      throwsArgumentError,
    );
    final changes = List.generate(1001, (i) => PositionChange.unpin('$i'));
    expect(PositionBatch(changes.take(1000)).changes, hasLength(1000));
    expect(() => PositionBatch(changes), throwsArgumentError);
  });

  test('validates both thought endpoints and similarity before sending', () async {
    final snapshot = await graph.load();
    api.requests.clear();
    for (final source in ['c', 'missing']) {
      await expectLater(
        graph.createRelation(snapshot.graph, source, 'b', 0),
        throwsA(GraphFailure.invalid),
      );
    }
    for (final target in ['a', 'c', 'missing']) {
      await expectLater(
        graph.createRelation(snapshot.graph, 'a', target, 0),
        throwsA(GraphFailure.invalid),
      );
    }
    for (final value in [-1.01, 1.01, double.nan, double.infinity]) {
      await expectLater(
        graph.createRelation(snapshot.graph, 'a', 'b', value),
        throwsA(GraphFailure.invalid),
      );
      await expectLater(graph.updateRelation('r', value), throwsA(GraphFailure.invalid));
    }
    expect(api.requests, isEmpty);
    expect(Similarity(-1).value, -1);
    expect(Similarity(1).value, 1);
  });

  test('preserves relation ordering and uses the undirected endpoints', () async {
    final snapshot = await graph.load();
    api.requests.clear();
    api.respond = (request) async => switch (request.method) {
      HttpMethod.get when request.path.startsWith('/thoughts') => [
        relationJson(similarity: 1),
        relationJson(),
      ],
      HttpMethod.delete => null,
      _ => relationJson(),
    };
    final list = await graph.listRelations('a');
    expect(list.map((r) => r.similarity.value), [1, -0.5]);
    expect(list.first.otherThought('a'), 'b');
    expect(list.first.otherThought('b'), 'a');
    expect((await graph.getRelation('r')).id, 'r');
    await graph.createRelation(snapshot.graph, 'a', 'b', -1);
    await graph.updateRelation('r', 1);
    await graph.deleteRelation('r');
    expect(api.requests.map((request) => (request.method, request.path)), [
      (HttpMethod.get, '/thoughts/a/relations'),
      (HttpMethod.get, '/relations/r'),
      (HttpMethod.post, '/relations'),
      (HttpMethod.patch, '/relations/r'),
      (HttpMethod.delete, '/relations/r'),
    ]);
    expect(api.requests.map((request) => request.body), [
      null,
      null,
      {'source_id': 'a', 'target_id': 'b', 'similarity': -1.0},
      {'similarity': 1.0},
      null,
    ]);
  });
}
