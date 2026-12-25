import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../../features/cognition/presentation/l10n/cognition_strings.dart';
import '../../features/insights/presentation/cluster_pages.dart';
import '../../features/insights/presentation/cluster_thought_page.dart';
import '../../features/journal/presentation/journal_page.dart';
import '../di/cognition_providers.dart';
import '../home_page.dart';
import 'cluster_session_gate.dart';
import 'cognition_session_gate.dart';

GoRouter createAppRouter() {
  return GoRouter(
    routes: [
      GoRoute(
        path: '/journal',
        name: 'journal',
        builder: (context, state) => const JournalPage(),
      ),
      GoRoute(
        path: '/',
        builder: (context, state) => Localizations.override(
          context: context,
          delegates: const [CognitionStrings.delegate],
          child: HomePage(
            onOpenClusters: () => context.go('/clusters'),
            openSearch: () => context.pushNamed('thoughtSearch'),
            openEntry: (entryId) => context.pushNamed(
              'entryThoughts',
              pathParameters: {'entryId': entryId},
            ),
          ),
        ),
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
          GoRoute(
            name: 'thoughtSearch',
            path: 'thoughts/search',
            builder: (context, state) => Localizations.override(
              context: context,
              delegates: const [CognitionStrings.delegate],
              child: CognitionSessionGate(
                child: ThoughtSearchPage(
                  openEntry: (entryId) => context.pushNamed(
                    'entryThoughts',
                    pathParameters: {'entryId': entryId},
                  ),
                ),
              ),
            ),
          ),
          GoRoute(
            name: 'entryThoughts',
            path: 'entries/:entryId/thoughts',
            builder: (context, state) => Localizations.override(
              context: context,
              delegates: const [CognitionStrings.delegate],
              child: CognitionSessionGate(
                child: EntryThoughtsPage(
                  entryId: state.pathParameters['entryId']!,
                  openSearch: () => context.pushNamed('thoughtSearch'),
                ),
              ),
            ),
          ),
        ],
      ),
    ],
  );
}

String _clusterPath(String id) => '/clusters/${Uri.encodeComponent(id)}';
