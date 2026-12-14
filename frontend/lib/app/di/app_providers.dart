import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../router/app_router.dart';

export 'core_providers.dart' show dioProvider;

final routerProvider = Provider((ref) {
  final router = createAppRouter();
  ref.onDispose(router.dispose);
  return router;
});
