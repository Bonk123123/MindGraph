import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../../features/cognition/presentation/l10n/cognition_strings.dart';
import '../../features/journal/presentation/journal_page.dart';
import '../di/cognition_providers.dart';
import '../home_page.dart';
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
            openSearch: () => context.pushNamed('thoughtSearch'),
            openEntry: (entryId) => context.pushNamed(
              'entryThoughts',
              pathParameters: {'entryId': entryId},
            ),
          ),
        ),
        routes: [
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
