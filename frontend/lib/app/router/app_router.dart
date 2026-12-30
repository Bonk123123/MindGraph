import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/insights/presentation/cluster_pages.dart';
import '../../features/insights/presentation/cluster_thought_page.dart';
import '../../features/profile/presentation/profile_page.dart';
import '../../l10n/app_localizations.dart';
import '../../shared/presentation/widgets/app_status.dart';
import '../di/cognition_providers.dart';
import '../di/identity_providers.dart';
import '../home_page.dart';
import '../workflows/graph_workflow.dart';
import '../workflows/thoughts_workflow.dart';
import 'session_page.dart';

GoRouter createAppRouter({
  required SessionState Function() session,
  required Listenable refreshListenable,
}) {
  return GoRouter(
    refreshListenable: refreshListenable,
    redirect: (context, state) {
      final status = session().status;
      final path = state.uri.path;
      final auth = path == '/sign-in' || path == '/register';
      if (status == SessionStatus.restoring) return null;
      if (status == SessionStatus.signedIn) {
        return auth ? _destination(state.uri) : null;
      }
      if (auth) return null;
      if (path == '/') return '/sign-in';
      return Uri(
        path: '/sign-in',
        queryParameters: {'from': state.uri.toString()},
      ).toString();
    },
    routes: [
      for (final path in ['sign-in', 'register'])
        GoRoute(
          path: '/$path',
          builder: (context, state) => SessionPage(
            registering: path == 'register',
            destination: _destination(state.uri),
          ),
        ),
      GoRoute(
        path: '/',
        builder: (context, state) => _Protected(
          child: HomePage(
            journal: state.uri.queryParameters['tab'] == 'journal',
          ),
        ),
        routes: [
          GoRoute(
            path: 'journal',
            name: 'journal',
            redirect: (_, _) => '/?tab=journal',
          ),
          GoRoute(
            path: 'profile',
            name: 'profile',
            builder: (context, state) => const _Protected(child: ProfilePage()),
          ),
          GoRoute(path: 'graph', name: 'graph', redirect: (_, _) => '/'),
          GoRoute(
            path: 'thoughts/search',
            name: 'thoughtSearch',
            builder: (context, state) => _Protected(
              child: ThoughtSearchPage(
                openEntry: (id) => context.pushNamed(
                  'entryThoughts',
                  pathParameters: {'entryId': id},
                ),
              ),
            ),
          ),
          GoRoute(
            path: 'entries/:entryId/thoughts',
            name: 'entryThoughts',
            builder: (context, state) => _Protected(
              child: ThoughtsWorkflow(
                key: ValueKey(state.pathParameters['entryId']),
                entryId: state.pathParameters['entryId']!,
              ),
            ),
          ),
          GoRoute(
            path: 'thoughts/:thoughtId',
            name: 'thought',
            builder: (context, state) => _Protected(
              child: ClusterThoughtPage(
                thoughtId: state.pathParameters['thoughtId']!,
              ),
            ),
          ),
          GoRoute(
            path: 'clusters',
            name: 'clusters',
            builder: (context, state) => _Protected(
              child: ClusterListPage.routed(
                onOpenCluster: (context, id) => context.goNamed(
                  'cluster',
                  pathParameters: {'clusterId': id},
                ),
              ),
            ),
            routes: [
              GoRoute(
                path: ':clusterId',
                name: 'cluster',
                builder: (context, state) => _Protected(
                  child: ClusterWorkflow(
                    clusterId: state.pathParameters['clusterId']!,
                  ),
                ),
                routes: [
                  GoRoute(
                    path: 'thoughts/:thoughtId',
                    name: 'clusterThought',
                    builder: (context, state) => _Protected(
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

// Only resume local application routes. Reject authentication loops and
// external URLs, including protocol-relative and backslash variants.
String _destination(Uri auth) {
  final from = auth.queryParameters['from'];
  if (from == null || !from.startsWith('/') || from.contains(r'\')) return '/';
  final uri = Uri.tryParse(from);
  if (uri == null || uri.hasAuthority || uri.hasScheme) return '/';
  final segments = uri.pathSegments;
  if (segments.any(
    (s) => s.isEmpty || s == '.' || s == '..' || s.contains('/'),
  )) {
    return '/';
  }
  return switch (segments) {
    ['journal'] || ['profile'] || ['graph'] || ['clusters'] => from,
    ['thoughts', _] || ['entries', _, 'thoughts'] => from,
    ['clusters', _] || ['clusters', _, 'thoughts', _] => from,
    _ => '/',
  };
}

class _Protected extends ConsumerWidget {
  const _Protected({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sessionId = ref.watch(
      sessionControllerProvider.select((state) => state.sessionId),
    );
    if (sessionId == null) {
      return Scaffold(
        body: AppLoading(label: AppLocalizations.of(context).loading),
      );
    }
    return KeyedSubtree(key: ObjectKey(sessionId), child: child);
  }
}
