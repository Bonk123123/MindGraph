import 'package:go_router/go_router.dart';

import '../../features/insights/presentation/cluster_pages.dart';
import '../../features/insights/presentation/cluster_thought_page.dart';
import '../home_page.dart';
import 'cluster_session_gate.dart';

GoRouter createAppRouter() {
  return GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) =>
            HomePage(onOpenClusters: () => context.go('/clusters')),
        routes: [
          GoRoute(
            path: 'clusters',
            builder: (context, state) => ClusterSessionGate(
              child: ClusterListPage.routed(
                onOpenCluster: (context, id) => context.go(_clusterPath(id)),
              ),
            ),
            routes: [
              GoRoute(
                path: ':clusterId',
                builder: (context, state) {
                  final id = state.pathParameters['clusterId']!;
                  return ClusterSessionGate(
                    child: ClusterDetailPage(
                      clusterId: id,
                      onOpenThought: (context, thoughtId, _) {
                        final thought = Uri.encodeComponent(thoughtId);
                        context.go('${_clusterPath(id)}/thoughts/$thought');
                      },
                    ),
                  );
                },
                routes: [
                  GoRoute(
                    path: 'thoughts/:thoughtId',
                    builder: (context, state) => ClusterSessionGate(
                      child: ClusterThoughtPage(
                        clusterId: state.pathParameters['clusterId']!,
                        thoughtId: state.pathParameters['thoughtId']!,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    ],
  );
}

String _clusterPath(String id) => '/clusters/${Uri.encodeComponent(id)}';
