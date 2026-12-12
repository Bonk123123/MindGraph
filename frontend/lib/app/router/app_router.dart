import 'package:go_router/go_router.dart';

import '../home_page.dart';

GoRouter createAppRouter() {
  return GoRouter(
    routes: [GoRoute(path: '/', builder: (context, state) => const HomePage())],
  );
}
