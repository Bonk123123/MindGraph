import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/cognition/application/cognition_actions.dart';
import '../../features/cognition/domain/cognition_repository.dart';
import '../../features/cognition/domain/thought.dart';
import '../../features/cognition/infrastructure/local_verified_manual_sources.dart';
import '../../features/cognition/infrastructure/remote_cognition_repository.dart';
import '../../features/cognition/presentation/cognition_controllers.dart';
import '../../features/cognition/presentation/entry_thoughts_view.dart';
import '../../features/cognition/presentation/thought_search_view.dart';
import 'identity_providers.dart';

final cognitionRepositoryProvider = Provider<CognitionRepository>((ref) {
  ref.watch(sessionControllerProvider.select((session) => session.sessionId));
  final client = ref.watch(authenticatedDioProvider);
  return RemoteCognitionRepository(CognitionDataSource(client.request));
});

final cognitionActionsProvider = Provider(
  (ref) => CognitionActions(
    ref.watch(cognitionRepositoryProvider),
    verifiedManualSources: const LocalVerifiedManualSources(),
  ),
);

final entryThoughtsControllerProvider = StateNotifierProvider.autoDispose
    .family<EntryThoughtsController, AsyncValue<EntryThoughts>, String>(
      (ref, entryId) {
        final controller = EntryThoughtsController(
          ref.watch(cognitionActionsProvider),
          entryId,
        );
        unawaited(controller.refresh());
        return controller;
      },
    );

final thoughtSearchControllerProvider = StateNotifierProvider.autoDispose
    .family<ThoughtSearchController, AsyncValue<List<SearchHit>>?, Object>(
      (ref, route) =>
          ThoughtSearchController(ref.watch(cognitionActionsProvider)),
    );

/// App entry point for an entry's thoughts. The entry ID resolves its source.
class EntryThoughtsPage extends ConsumerWidget {
  const EntryThoughtsPage({
    required this.entryId,
    required this.openSearch,
    super.key,
  });

  final String entryId;
  final VoidCallback openSearch;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = entryThoughtsControllerProvider(entryId);
    return EntryThoughtsView(
      state: ref.watch(provider),
      controller: ref.read(provider.notifier),
      openSearch: openSearch,
    );
  }
}

/// App entry point for global thought search.
class ThoughtSearchPage extends ConsumerStatefulWidget {
  const ThoughtSearchPage({required this.openEntry, super.key});

  final ValueChanged<String> openEntry;

  @override
  ConsumerState<ThoughtSearchPage> createState() => _ThoughtSearchPageState();
}

class _ThoughtSearchPageState extends ConsumerState<ThoughtSearchPage> {
  final _route = Object();

  @override
  Widget build(BuildContext context) {
    final provider = thoughtSearchControllerProvider(_route);
    final controller = ref.watch(provider.notifier);
    return ThoughtSearchView(
      key: ObjectKey(controller),
      state: ref.watch(provider),
      controller: controller,
      openEntry: widget.openEntry,
    );
  }
}
