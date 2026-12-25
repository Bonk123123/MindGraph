import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/insights/application/get_thought_detail.dart';
import '../../features/insights/application/manage_clusters.dart';
import '../../features/insights/domain/cluster.dart';
import '../../features/insights/domain/cluster_repository.dart';
import '../../features/insights/domain/thought_detail.dart';
import '../../features/insights/infrastructure/cluster_data_source.dart';
import '../../features/insights/infrastructure/remote_cluster_repository.dart';
import '../../features/insights/presentation/cluster_detail_controller.dart';
import 'identity_providers.dart';

final _remoteClusterRepositoryProvider = Provider.autoDispose((ref) {
  // Recreate insights state when the owning session changes.
  ref.watch(sessionControllerProvider.select((state) => state.sessionId));
  final client = ref.watch(authenticatedDioProvider);
  return RemoteClusterRepository(ClusterDataSource(client.request));
});

final clusterRepositoryProvider = Provider.autoDispose<ClusterRepository>(
  (ref) => ref.watch(_remoteClusterRepositoryProvider),
);

final getThoughtDetailProvider = Provider.autoDispose<GetThoughtDetail>(
  (ref) => GetThoughtDetail(ref.watch(_remoteClusterRepositoryProvider)),
);

final thoughtDetailProvider = FutureProvider.autoDispose
    .family<ThoughtDetail, String>(
      (ref, id) => ref.watch(getThoughtDetailProvider)(id),
    );

final manageClustersProvider = Provider.autoDispose<ManageClusters>(
  (ref) => ManageClusters(ref.watch(clusterRepositoryProvider)),
);

final clusterListProvider = FutureProvider.autoDispose<List<Cluster>>(
  (ref) => ref.watch(manageClustersProvider).list(),
);

final clusterDetailProvider = StateNotifierProvider.autoDispose
    .family<ClusterDetailController, ClusterDetailState, String>(
      (ref, id) {
        final controller = ClusterDetailController(
          ref.watch(manageClustersProvider),
          id,
          () => ref.invalidate(clusterListProvider),
        );
        // A route change can unmount detail while a write is reconciling.
        KeepAliveLink? mutationLink;
        final removeListener = controller.addListener(
          (state) {
            if (state.mutating) {
              mutationLink ??= ref.keepAlive();
            } else {
              mutationLink?.close();
              mutationLink = null;
            }
          },
          fireImmediately: false,
        );
        ref.onDispose(removeListener);
        return controller;
      },
    );
