import 'package:go_router/go_router.dart';

import '../../features/journal/presentation/journal_page.dart';
import '../home_page.dart';

GoRouter createAppRouter() {
  return GoRouter(
    routes: [
      GoRoute(path: '/', builder: (context, state) => const HomePage()),
      GoRoute(
        path: '/journal',
        name: 'journal',
        builder: (context, state) => const JournalPage(),
      ),
    ],
  );
}
