import 'package:flutter_test/flutter_test.dart';
import 'package:mindgraph/core/errors/failure.dart';
import 'package:mindgraph/core/network/dio_client.dart';
import 'package:mindgraph/features/insights/application/cluster_failure.dart';
import 'package:mindgraph/features/insights/application/get_thought_detail.dart';
import 'package:mindgraph/features/insights/application/manage_clusters.dart';
import 'package:mindgraph/features/insights/domain/cluster_changes.dart';
import 'package:mindgraph/features/insights/infrastructure/cluster_data_source.dart';
import 'package:mindgraph/features/insights/infrastructure/remote_cluster_repository.dart';

const _cluster = {
  'id': 'cluster',
  'user_id': 'owner',
  'title': 'Original',
  'description': 'Description',
  'centroid': [0, -0.5, 1],
  'importance': 1,
  'created_at': '2026-03-01T10:00:00Z',
  'updated_at': '2026-03-02T10:00:00Z',
};

const _member = {
  'cluster_id': 'cluster',
  'thought_id': 'thought',
  'entry_id': 'entry',
  'title': 'First',
  'content': 'Content',
  'type': 'idea',
  'relevance': 1,
  'created_at': '2026-03-01T11:00:00+01:00',
};

void main() {
  test('thought detail maps the standalone thought response', () async {
    final getThought = GetThoughtDetail(
      RemoteClusterRepository(
        ClusterDataSource((method, path, {body}) async {
          expect(method, HttpMethod.get);
          expect(path, '/thoughts/thought');
          expect(body, isNull);
          return {
            'id': 'thought',
            'entry_id': 'entry',
            'title': 'Updated thought',
            'content': 'Updated content',
          };
        }),
      ),
    );

    final thought = await getThought('thought');
    expect(thought.id, 'thought');
    expect(thought.title, 'Updated thought');
    expect(thought.content, 'Updated content');
  });

  test('maps invalid thought detail payloads to unavailable', () async {
    final getThought = GetThoughtDetail(
      RemoteClusterRepository(
        ClusterDataSource((method, path, {body}) async => _member),
      ),
    );

    await expectLater(getThought('thought'), throwsA(ClusterFailure.unavailable));
  });

  test('uses the unversioned endpoints and maps complete responses', () async {
    final requests = <(HttpMethod, String, Map<String, Object?>?)>[];
    final clusters = ManageClusters(
      RemoteClusterRepository(
        ClusterDataSource((method, path, {body}) async {
          requests.add((method, path, body));
          return switch ((method, path)) {
            (HttpMethod.get, '/clusters') => [_cluster],
            (HttpMethod.get, '/clusters/cluster') => _cluster,
            (HttpMethod.patch, '/clusters/cluster') => {
              ..._cluster,
              'title': 'Renamed',
              'importance': 0,
            },
            (HttpMethod.get, '/clusters/cluster/thoughts') => [
              _member,
              {..._member, 'thought_id': 'other', 'relevance': -0.25},
            ],
            (HttpMethod.delete, _) => null,
            _ => throw StateError('Unexpected request'),
          };
        }),
      ),
    );

    final cluster = (await clusters.list()).single;
    expect(cluster.id, 'cluster');
    expect(cluster.userId, 'owner');
    expect(cluster.title, 'Original');
    expect(cluster.description, 'Description');
    expect(cluster.centroid, [0.0, -0.5, 1.0]);
    expect(() => cluster.centroid.clear(), throwsUnsupportedError);
    expect(cluster.importance, 1.0);
    expect(cluster.createdAt, DateTime.utc(2026, 3, 1, 10));
    expect(cluster.updatedAt, DateTime.utc(2026, 3, 2, 10));
    expect((await clusters.get(cluster.id)).id, cluster.id);

    final updated = await clusters.update(
      cluster.id,
      ClusterChanges(title: ' Renamed ', importance: 0),
    );
    expect(updated.title, 'Renamed');
    expect(updated.importance, 0);
    expect(updated.description, cluster.description);

    final members = await clusters.listMembers(cluster.id);
    expect(members.map((member) => member.relevance), [1.0, -0.25]);
    expect(members.first.clusterId, cluster.id);
    expect(members.first.thoughtId, 'thought');
    expect(members.first.entryId, 'entry');
    expect(members.first.title, 'First');
    expect(members.first.content, 'Content');
    expect(members.first.type, 'idea');
    expect(members.first.createdAt, DateTime.utc(2026, 3, 1, 10));

    await clusters.removeMember(cluster.id, 'thought');
    await clusters.delete(cluster.id);
    expect(requests.map((request) => (request.$1, request.$2)), [
      (HttpMethod.get, '/clusters'),
      (HttpMethod.get, '/clusters/cluster'),
      (HttpMethod.patch, '/clusters/cluster'),
      (HttpMethod.get, '/clusters/cluster/thoughts'),
      (HttpMethod.delete, '/clusters/cluster/thoughts/thought'),
      (HttpMethod.delete, '/clusters/cluster'),
    ]);
    expect(requests.map((request) => request.$3), [
      null,
      null,
      {'title': 'Renamed', 'importance': 0},
      null,
      null,
      null,
    ]);
  });

  test('translates malformed payloads and transport failures', () async {
    final repository = RemoteClusterRepository(
      ClusterDataSource((method, path, {body}) async => switch (path) {
        '/clusters/bad' => {..._cluster, 'centroid': ['bad']},
        '/clusters/date' => {..._cluster, 'created_at': 'bad'},
        '/clusters/missing' => throw Failure.notFound,
        '/clusters/rejected' => throw Failure.invalidRequest,
        '/clusters/offline' => throw Failure.serviceUnavailable,
        _ => [],
      }),
    );
    final clusters = ManageClusters(repository);
    expect(await clusters.list(), isEmpty);
    for (final (id, failure) in [
      ('bad', ClusterFailure.unavailable),
      ('date', ClusterFailure.unavailable),
      ('missing', ClusterFailure.missing),
      ('rejected', ClusterFailure.rejected),
      ('offline', ClusterFailure.unavailable),
    ]) {
      await expectLater(clusters.get(id), throwsA(failure));
    }
  });

  test('a malformed cluster list item makes the list unavailable', () async {
    final clusters = ManageClusters(
      RemoteClusterRepository(
        ClusterDataSource((method, path, {body}) async {
          expect(method, HttpMethod.get);
          expect(path, '/clusters');
          return [
            _cluster,
            {..._cluster, 'id': 'other', 'centroid': [double.nan]},
          ];
        }),
      ),
    );

    await expectLater(clusters.list(), throwsA(ClusterFailure.unavailable));
  });

  test('sends a description-only PATCH and maps the server response', () async {
    final clusters = ManageClusters(
      RemoteClusterRepository(
        ClusterDataSource((method, path, {body}) async {
          expect(method, HttpMethod.patch);
          expect(path, '/clusters/cluster');
          expect(body, {'description': 'Updated description'});
          return {
            ..._cluster,
            'description': 'Updated description',
            'updated_at': '2026-03-03T10:00:00Z',
          };
        }),
      ),
    );

    final updated = await clusters.update(
      'cluster',
      ClusterChanges(description: ' Updated description '),
    );
    expect(updated.title, 'Original');
    expect(updated.importance, 1.0);
    expect(updated.description, 'Updated description');
    expect(updated.updatedAt, DateTime.utc(2026, 3, 3, 10));
  });

  test('a padded title edit preserves a concurrent server rename', () async {
    final clusters = ManageClusters(
      RemoteClusterRepository(
        ClusterDataSource((method, path, {body}) async {
          expect(path, '/clusters/cluster');
          if (method == HttpMethod.get) return _cluster;
          expect(method, HttpMethod.patch);
          expect(body, {'importance': 0.75});
          return {
            ..._cluster,
            'title': 'Renamed by another client',
            ...body!,
          };
        }),
      ),
    );

    final snapshot = await clusters.get('cluster');
    final changes = ClusterChanges.fromEdit(
      snapshot,
      title: ' ${snapshot.title} ',
      description: snapshot.description,
      importance: 0.75,
    );
    final updated = await clusters.update(snapshot.id, changes);

    expect(updated.title, 'Renamed by another client');
    expect(updated.importance, 0.75);
  });

  test(
    'rejects a membership response containing non-finite relevance',
    () async {
      final clusters = ManageClusters(
        RemoteClusterRepository(
          ClusterDataSource(
            (method, path, {body}) async => [
              _member,
              {..._member, 'thought_id': 'other', 'relevance': double.infinity},
            ],
          ),
        ),
      );

      await expectLater(
        clusters.listMembers('cluster'),
        throwsA(ClusterFailure.unavailable),
      );
    },
  );

  test('a malformed member ID cannot change the delete route', () async {
    final clusters = ManageClusters(
      RemoteClusterRepository(
        ClusterDataSource((method, path, {body}) async {
          fail('Invalid identifier reached the transport');
        }),
      ),
    );
    await expectLater(
      clusters.removeMember('cluster', '..'),
      throwsA(ClusterFailure.rejected),
    );
  });

  test('distinguishes empty memberships from a missing cluster', () async {
    const clusterId = 'c0a80101-1234-4567-89ab-0123456789ab';
    const thoughtId = 'c0a80102-1234-4567-89ab-0123456789ab';
    var clusterExists = true;
    final clusters = ManageClusters(
      RemoteClusterRepository(
        ClusterDataSource((method, path, {body}) async {
          expect(body, isNull);
          if (method == HttpMethod.get) {
            expect(path, '/clusters/$clusterId/thoughts');
            if (clusterExists) return [];
          } else {
            expect(method, HttpMethod.delete);
            expect(path, '/clusters/$clusterId/thoughts/$thoughtId');
          }
          throw Failure.notFound;
        }),
      ),
    );

    expect(await clusters.listMembers(clusterId), isEmpty);
    clusterExists = false;
    await expectLater(
      clusters.listMembers(clusterId),
      throwsA(ClusterFailure.missing),
    );
    await expectLater(
      clusters.removeMember(clusterId, thoughtId),
      throwsA(ClusterFailure.missing),
    );
  });
}
