import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/mind_map/application/manage_graph.dart';
import '../../features/mind_map/domain/graph_repository.dart';
import '../../features/mind_map/domain/relation.dart';
import '../../features/mind_map/infrastructure/graph_data_source.dart';
import '../../features/mind_map/infrastructure/remote_graph_repository.dart';
import '../../features/mind_map/presentation/graph_controller.dart';
import 'identity_providers.dart';

final graphRepositoryProvider = Provider.autoDispose<GraphRepository>((ref) {
  ref.watch(sessionControllerProvider.select((state) => state.sessionId));
  final client = ref.watch(authenticatedDioProvider);
  return RemoteGraphRepository(GraphDataSource(client.request));
});

final manageGraphProvider = Provider.autoDispose<ManageGraph>(
  (ref) => ManageGraph(ref.watch(graphRepositoryProvider)),
);

final graphControllerProvider =
    StateNotifierProvider.autoDispose<GraphController, GraphState>((ref) {
      final controller = GraphController(ref.watch(manageGraphProvider));
      KeepAliveLink? pending;
      final removeListener = controller.addListener((state) {
        if (state.busy) {
          pending ??= ref.keepAlive();
        } else {
          pending?.close();
          pending = null;
        }
      });
      ref.onDispose(removeListener);
      return controller;
    });

final thoughtRelationsProvider = FutureProvider.autoDispose
    .family<List<Relation>, String>((ref, id) {
      // A reconciled snapshot invalidates any pending list for this thought.
      ref.watch(graphControllerProvider.select((state) => state.snapshot));
      return ref.watch(manageGraphProvider).listRelations(id);
    });
