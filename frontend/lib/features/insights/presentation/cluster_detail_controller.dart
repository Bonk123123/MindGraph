import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../application/cluster_failure.dart';
import '../application/manage_clusters.dart';
import '../domain/cluster.dart';
import '../domain/cluster_changes.dart';

typedef ClusterDetailState = ({
  AsyncValue<Cluster> cluster,
  AsyncValue<List<ClusterMembership>> members,
  bool mutating,
  ClusterFailure? mutationFailure,
});

final class ClusterDetailController extends StateNotifier<ClusterDetailState> {
  ClusterDetailController(this._clusters, this._id, this._onChanged)
    : super((
        cluster: const AsyncLoading(),
        members: const AsyncLoading(),
        mutating: false,
        mutationFailure: null,
      )) {
    unawaited(_load());
  }

  final ManageClusters _clusters;
  final String _id;
  final void Function() _onChanged;

  Future<void> reload() async {
    if (!mounted || state.mutating || state.members.isLoading) return;
    await _load();
  }

  Future<void> update(ClusterChanges changes) => _mutate(() async {
    final updated = await _clusters.update(_id, changes);
    if (!mounted) return;
    state = (
      cluster: AsyncData(updated),
      members: state.members,
      mutating: true,
      mutationFailure: null,
    );
    _onChanged();
  });

  Future<void> delete() => _mutate(() async {
    await _clusters.delete(_id);
    if (!mounted) return;
    _markMissing(StackTrace.current);
    _onChanged();
  });

  Future<void> removeMember(String thoughtId) => _mutate(() async {
    try {
      await _clusters.removeMember(_id, thoughtId);
    } on ClusterFailure catch (failure) {
      // The membership or its entire cluster may already have disappeared.
      if (failure != ClusterFailure.missing) rethrow;
    }
    if (!mounted) return;
    // Reconcile first so the list refresh can observe a concurrent deletion.
    await _load();
    if (mounted) _onChanged();
  });

  Future<void> _load() async {
    state = (
      cluster: const AsyncLoading(),
      members: const AsyncLoading(),
      mutating: state.mutating,
      mutationFailure: null,
    );
    final cluster = await AsyncValue.guard(() => _clusters.get(_id));
    if (!mounted) return;
    state = (
      cluster: cluster,
      members: cluster.hasValue ? state.members : const AsyncData([]),
      mutating: state.mutating,
      mutationFailure: null,
    );
    if (!cluster.hasValue) {
      if (cluster.error == ClusterFailure.missing && !state.mutating) {
        _onChanged();
      }
      return;
    }

    final members = await AsyncValue.guard(() => _clusters.listMembers(_id));
    if (!mounted) return;
    if (members.error == ClusterFailure.missing) {
      // The cluster was deleted between the detail and membership requests.
      _markMissing(members.stackTrace!);
      if (!state.mutating) _onChanged();
      return;
    }
    state = (
      cluster: state.cluster,
      members: members,
      mutating: state.mutating,
      mutationFailure: null,
    );
  }

  Future<void> _mutate(Future<void> Function() action) async {
    if (!mounted ||
        state.mutating ||
        state.members.isLoading ||
        !state.cluster.hasValue) {
      return;
    }
    state = (
      cluster: state.cluster,
      members: state.members,
      mutating: true,
      mutationFailure: null,
    );
    try {
      await action();
    } on ClusterFailure catch (failure, stack) {
      if (!mounted) return;
      if (failure == ClusterFailure.missing) {
        _markMissing(stack);
        _onChanged();
      } else {
        state = (
          cluster: state.cluster,
          members: state.members,
          mutating: true,
          mutationFailure: failure,
        );
      }
    } finally {
      if (mounted) {
        state = (
          cluster: state.cluster,
          members: state.members,
          mutating: false,
          mutationFailure: state.mutationFailure,
        );
      }
    }
  }

  void _markMissing(StackTrace stack) {
    state = (
      cluster: AsyncError(ClusterFailure.missing, stack),
      members: const AsyncData([]),
      mutating: state.mutating,
      mutationFailure: null,
    );
  }
}
