import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/cognition/application/cognition_actions.dart';
import '../../features/cognition/infrastructure/local_verified_manual_sources.dart';
import '../../features/cognition/presentation/cognition_controllers.dart';
import '../router/app_router.dart';
import '../workflows/thought_writes.dart';
import 'cognition_providers.dart';
import 'identity_providers.dart';

export 'core_providers.dart' show dioProvider;

// The journal badge and thoughts page share the same controller per entry.
final thoughtsControllerOverride = entryThoughtsControllerProvider.overrideWith(
  (ref, entryId) {
    final actions = CognitionActions(
      observeThoughtWrites(ref, ref.watch(cognitionRepositoryProvider)),
      verifiedManualSources: const LocalVerifiedManualSources(),
    );
    final controller = EntryThoughtsController(actions, entryId);
    unawaited(controller.refresh());
    return controller;
  },
);

final routerProvider = Provider<GoRouter>((ref) {
  final changes = _SessionChanges();
  ref.listen(sessionControllerProvider, (_, _) => changes.refresh());
  final router = createAppRouter(
    session: () => ref.read(sessionControllerProvider),
    refreshListenable: changes,
  );
  ref.onDispose(() {
    router.dispose();
    changes.dispose();
  });
  return router;
});

class _SessionChanges extends ChangeNotifier {
  void refresh() => notifyListeners();
}
