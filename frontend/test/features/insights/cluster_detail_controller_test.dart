import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mindgraph/app/di/insights_providers.dart';
import 'package:mindgraph/features/insights/application/cluster_failure.dart';
import 'package:mindgraph/features/insights/application/manage_clusters.dart';
import 'package:mindgraph/features/insights/domain/cluster.dart';
import 'package:mindgraph/features/insights/domain/cluster_changes.dart';
import 'package:mindgraph/features/insights/domain/cluster_repository.dart';
import 'package:mindgraph/features/insights/presentation/cluster_detail_controller.dart';

void main() {
  late _Repository repository;
  late ClusterDetailController controller;
  late int invalidations;
  late List<Cluster?> listedAtInvalidation;

  setUp(() async {
    repository = _Repository();
    invalidations = 0;
    listedAtInvalidation = [];
    controller = ClusterDetailController(
      ManageClusters(repository),
      'cluster',
      () {
        invalidations++;
        listedAtInvalidation.add(repository.cluster);
      },
    );
    expect(controller.state.cluster.isLoading, isTrue);
    await pumpEventQueue();
  });

  tearDown(() => controller.dispose());

  test('uses the PATCH response and prevents an overlapping write', () async {
    final update = Completer<Cluster>();
    repository.pendingUpdate = update;
    final changes = ClusterChanges(title: 'New');
    final pending = controller.update(changes);
    expect(controller.state.mutating, isTrue);
    await controller.delete();
    expect(repository.deleted, isFalse);
    expect(repository.changes, same(changes));

    final updated = _cluster('Server title', [0.25]);
    update.complete(updated);
    await pending;
    expect(controller.state.cluster.requireValue, same(updated));
    expect(controller.state.members.requireValue.single.thoughtId, 'thought');
    expect(controller.state.mutating, isFalse);
    expect(invalidations, 1);
  });

  test(
    'successful deletion marks detail missing and refreshes the list',
    () async {
      await controller.delete();
      expect(repository.deleted, isTrue);
      expect(controller.state.cluster.error, ClusterFailure.missing);
      expect(controller.state.members.requireValue, isEmpty);
      expect(controller.state.mutating, isFalse);
      expect(invalidations, 1);
    },
  );

  test('a PATCH 404 clears stale detail and memberships', () async {
    final update = Completer<Cluster>();
    repository.pendingUpdate = update;
    final pending = controller.update(ClusterChanges(title: 'New'));

    update.completeError(ClusterFailure.missing);
    await pending;

    expect(controller.state.cluster.error, ClusterFailure.missing);
    expect(controller.state.members.requireValue, isEmpty);
    expect(controller.state.mutationFailure, isNull);
    expect(controller.state.mutating, isFalse);
    expect(invalidations, 1);
  });

  test('a rejected PATCH preserves detail and permits retry', () async {
    final original = controller.state.cluster.requireValue;
    final members = controller.state.members.requireValue;
    final rejected = Completer<Cluster>();
    repository.pendingUpdate = rejected;
    final firstAttempt = controller.update(ClusterChanges(title: 'New'));
    rejected.completeError(ClusterFailure.rejected);
    await firstAttempt;

    expect(controller.state.cluster.requireValue, same(original));
    expect(controller.state.members.requireValue, members);
    expect(controller.state.mutationFailure, ClusterFailure.rejected);
    expect(controller.state.mutating, isFalse);
    expect(invalidations, 0);

    final retry = Completer<Cluster>();
    repository.pendingUpdate = retry;
    final corrected = ClusterChanges(title: 'Corrected');
    final secondAttempt = controller.update(corrected);
    expect(repository.changes, same(corrected));
    expect(controller.state.mutationFailure, isNull);
    final updated = _cluster('Corrected', original.centroid);
    retry.complete(updated);
    await secondAttempt;

    expect(controller.state.cluster.requireValue, same(updated));
    expect(controller.state.members.requireValue, members);
    expect(controller.state.mutating, isFalse);
    expect(invalidations, 1);
  });

  test(
    'failed deletion keeps detail and memberships and exposes the error',
    () async {
      repository.deleteFailure = ClusterFailure.unavailable;
      await controller.delete();
      expect(controller.state.cluster.requireValue.title, 'Original');
      expect(controller.state.members.requireValue.single.thoughtId, 'thought');
      expect(controller.state.mutationFailure, ClusterFailure.unavailable);
      expect(controller.state.mutating, isFalse);
      expect(invalidations, 0);

      repository.deleteFailure = null;
      await controller.delete();
      expect(controller.state.mutationFailure, isNull);
      expect(controller.state.cluster.error, ClusterFailure.missing);
    },
  );

  test('deleting an already missing cluster clears stale detail', () async {
    repository.cluster = null;
    repository.deleteFailure = ClusterFailure.missing;

    await controller.delete();

    expect(controller.state.cluster.error, ClusterFailure.missing);
    expect(controller.state.members.requireValue, isEmpty);
    expect(controller.state.mutationFailure, isNull);
    expect(controller.state.mutating, isFalse);
    expect(listedAtInvalidation, [null]);
  });

  test(
    'membership deletion reloads the updated centroid and members',
    () async {
      final remaining = _member('remaining');
      repository.members.add(remaining);
      await controller.removeMember('thought');
      expect(repository.removedId, 'thought');
      expect(controller.state.cluster.requireValue.centroid, [0.75]);
      expect(controller.state.members.requireValue, [remaining]);
      expect(controller.state.mutating, isFalse);
      expect(invalidations, 1);
    },
  );

  test(
    'removing the final member reconciles the server-deleted cluster',
    () async {
      await controller.removeMember('thought');
      expect(controller.state.cluster.error, ClusterFailure.missing);
      expect(controller.state.members.requireValue, isEmpty);
      expect(controller.state.mutationFailure, isNull);
      expect(controller.state.mutating, isFalse);
      expect(invalidations, 1);
    },
  );

  test('member removal keeps writes locked during reconciliation', () async {
    final remaining = _member('remaining');
    repository.members.add(remaining);
    final members = Completer<List<ClusterMembership>>();
    repository.pendingMembers = members;
    final removal = controller.removeMember('thought');
    await pumpEventQueue();

    expect(controller.state.cluster.requireValue.centroid, [0.75]);
    expect(controller.state.members.isLoading, isTrue);
    expect(controller.state.mutating, isTrue);
    await controller.delete();
    expect(repository.deleted, isFalse);

    members.complete([remaining]);
    await removal;
    expect(controller.state.members.requireValue, [remaining]);
    expect(controller.state.mutating, isFalse);
    expect(invalidations, 1);
  });

  test('membership 404 reloads and preserves a surviving cluster', () async {
    await controller.removeMember('stale');
    expect(controller.state.cluster.requireValue.title, 'Original');
    expect(controller.state.members.requireValue.single.thoughtId, 'thought');
    expect(controller.state.mutationFailure, isNull);
    expect(invalidations, 1);
  });

  test('failed member removal preserves data and can be retried', () async {
    final remaining = _member('remaining');
    repository.members.add(remaining);
    await controller.reload();
    final originalCluster = controller.state.cluster.requireValue;
    final originalMembers = controller.state.members.requireValue;

    repository.removeFailure = ClusterFailure.unavailable;
    await controller.removeMember('thought');
    expect(controller.state.cluster.requireValue, same(originalCluster));
    expect(controller.state.members.requireValue, originalMembers);
    expect(controller.state.mutationFailure, ClusterFailure.unavailable);
    expect(controller.state.mutating, isFalse);
    expect(invalidations, 0);

    repository.removeFailure = null;
    await controller.removeMember('thought');
    expect(controller.state.members.requireValue, [remaining]);
    expect(controller.state.mutationFailure, isNull);
    expect(controller.state.mutating, isFalse);
    expect(invalidations, 1);
  });

  test(
    'refreshes the list after a concurrent deletion during reconciliation',
    () async {
      repository.members.add(_member('remaining'));
      final members = Completer<List<ClusterMembership>>();
      repository.pendingMembers = members;
      final removal = controller.removeMember('thought');
      await pumpEventQueue();

      expect(repository.cluster, isNotNull);
      expect(controller.state.members.isLoading, isTrue);
      expect(invalidations, 0);

      repository.cluster = null;
      members.completeError(ClusterFailure.missing);
      await removal;

      expect(controller.state.cluster.error, ClusterFailure.missing);
      expect(controller.state.members.requireValue, isEmpty);
      expect(controller.state.mutationFailure, isNull);
      expect(controller.state.mutating, isFalse);
      expect(invalidations, 1);
      expect(listedAtInvalidation, [null]);
    },
  );

  test('unavailable memberships can be retried from loaded detail', () async {
    repository.membersFailure = ClusterFailure.unavailable;
    await controller.reload();
    expect(controller.state.cluster.requireValue.title, 'Original');
    expect(controller.state.members.error, ClusterFailure.unavailable);

    repository.membersFailure = null;
    await controller.reload();
    expect(controller.state.members.requireValue.single.thoughtId, 'thought');
  });

  test('retries the membership read after a committed removal', () async {
    final remaining = _member('remaining');
    repository.members.add(remaining);
    final refresh = Completer<List<ClusterMembership>>();
    repository.pendingMembers = refresh;
    final removal = controller.removeMember('thought');
    await pumpEventQueue();

    refresh.completeError(ClusterFailure.unavailable);
    await removal;

    expect(controller.state.cluster.requireValue.centroid, [0.75]);
    expect(controller.state.members.error, ClusterFailure.unavailable);
    expect(controller.state.members.hasValue, isFalse);
    expect(controller.state.mutationFailure, isNull);
    expect(controller.state.mutating, isFalse);
    expect(invalidations, 1);

    repository.pendingMembers = null;
    await controller.reload();

    expect(controller.state.members.requireValue, [remaining]);
    expect(repository.removalCalls, 1);
    expect(invalidations, 1);
  });

  test('a first-load membership 404 refreshes the list', () async {
    final members = Completer<List<ClusterMembership>>();
    final remote = _Repository()..pendingMembers = members;
    final container = ProviderContainer(
      overrides: [clusterRepositoryProvider.overrideWith((ref) => remote)],
    );
    addTearDown(container.dispose);
    final detail = clusterDetailProvider('cluster');
    container.listen(clusterListProvider, (_, _) {});
    expect(await container.read(clusterListProvider.future), [remote.cluster]);

    container.listen(detail, (_, _) {});
    await pumpEventQueue();
    expect(container.read(detail).cluster.requireValue.id, 'cluster');
    expect(container.read(detail).members.isLoading, isTrue);

    remote.cluster = null;
    members.completeError(ClusterFailure.missing);
    await pumpEventQueue();

    final state = container.read(detail);
    expect(state.cluster.error, ClusterFailure.missing);
    expect(state.members.requireValue, isEmpty);
    expect(state.mutationFailure, isNull);
    expect(await container.read(clusterListProvider.future), isEmpty);
  });

  test('a watched cluster list drops a cluster deleted during removal', () async {
    final remote = _Repository()..members.add(_member('remaining'));
    final container = ProviderContainer(
      overrides: [clusterRepositoryProvider.overrideWith((ref) => remote)],
    );
    addTearDown(container.dispose);
    final detail = clusterDetailProvider('cluster');
    container.listen(clusterListProvider, (_, _) {});
    container.listen(detail, (_, _) {});
    expect(await container.read(clusterListProvider.future), [remote.cluster]);
    await pumpEventQueue();
    expect(container.read(detail).members.requireValue, hasLength(2));

    final members = Completer<List<ClusterMembership>>();
    remote.pendingMembers = members;
    final removal = container.read(detail.notifier).removeMember('thought');
    await pumpEventQueue();
    expect(container.read(detail).members.isLoading, isTrue);
    // Let any early list refresh finish while the cluster still exists.
    expect(
      (await container.read(clusterListProvider.future)).single.id,
      'cluster',
    );

    remote.cluster = null;
    members.completeError(ClusterFailure.missing);
    await removal;

    expect(container.read(detail).cluster.error, ClusterFailure.missing);
    expect(await container.read(clusterListProvider.future), isEmpty);
  });

  test('leaving detail during removal still refreshes the list', () async {
    final remote = _Repository()..members.add(_member('remaining'));
    final container = ProviderContainer(
      overrides: [clusterRepositoryProvider.overrideWith((ref) => remote)],
    );
    addTearDown(container.dispose);
    final detail = clusterDetailProvider('cluster');
    container.listen(clusterListProvider, (_, _) {});
    final detailSubscription = container.listen(detail, (_, _) {});
    expect(await container.read(clusterListProvider.future), [remote.cluster]);
    await pumpEventQueue();

    final members = Completer<List<ClusterMembership>>();
    remote.pendingMembers = members;
    final activeController = container.read(detail.notifier);
    final removal = activeController.removeMember('thought');
    await pumpEventQueue();
    expect(container.read(detail).members.isLoading, isTrue);

    detailSubscription.close();
    await container.pump();
    expect(activeController.mounted, isTrue);

    remote.cluster = null;
    members.completeError(ClusterFailure.missing);
    await removal;

    expect(await container.read(clusterListProvider.future), isEmpty);
    await container.pump();
    expect(activeController.mounted, isFalse);
  });
}

class _Repository implements ClusterRepository {
  Cluster? cluster = _cluster('Original', [0.5]);
  final members = [_member('thought')];
  Completer<Cluster>? pendingUpdate;
  Completer<List<ClusterMembership>>? pendingMembers;
  ClusterChanges? changes;
  ClusterFailure? deleteFailure;
  ClusterFailure? membersFailure;
  ClusterFailure? removeFailure;
  bool deleted = false;
  String? removedId;
  int removalCalls = 0;

  @override
  Future<List<Cluster>> list() async => [if (cluster case final value?) value];

  @override
  Future<Cluster> get(String id) async =>
      cluster ?? (throw ClusterFailure.missing);

  @override
  Future<List<ClusterMembership>> listMembers(String id) async {
    if (membersFailure case final failure?) throw failure;
    if (cluster == null) throw ClusterFailure.missing;
    if (pendingMembers case final pending?) return pending.future;
    return List.unmodifiable(members);
  }

  @override
  Future<Cluster> update(String id, ClusterChanges changes) {
    this.changes = changes;
    return pendingUpdate!.future;
  }

  @override
  Future<void> delete(String id) async {
    if (deleteFailure case final failure?) throw failure;
    deleted = true;
    cluster = null;
  }

  @override
  Future<void> removeMember(String id, String thoughtId) async {
    removalCalls++;
    removedId = thoughtId;
    if (removeFailure case final failure?) throw failure;
    final index = members.indexWhere((member) => member.thoughtId == thoughtId);
    if (index == -1) throw ClusterFailure.missing;
    members.removeAt(index);
    cluster = members.isEmpty ? null : _cluster('Original', [0.75]);
  }
}

Cluster _cluster(String title, List<double> centroid) => Cluster(
  id: 'cluster',
  userId: 'owner',
  title: title,
  description: 'Description',
  centroid: centroid,
  importance: 0.5,
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);

ClusterMembership _member(String id) => ClusterMembership(
  clusterId: 'cluster',
  thoughtId: id,
  entryId: 'entry',
  title: id,
  content: 'Content',
  type: 'idea',
  relevance: 0.5,
  createdAt: DateTime.utc(2026),
);
