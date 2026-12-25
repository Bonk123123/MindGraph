import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/journal/application/journal_entries.dart';
import '../../features/journal/domain/entry_repository.dart';
import '../../features/journal/infrastructure/entry_data_source.dart';
import '../../features/journal/infrastructure/remote_entry_repository.dart';
import '../../features/journal/presentation/create_entry_controller.dart';
import '../../features/journal/presentation/entry_detail_controller.dart';
import '../../features/journal/presentation/entry_list_controller.dart';
import 'identity_providers.dart';

final journalSessionIdProvider = Provider<Object?>(
  (ref) =>
      ref.watch(sessionControllerProvider.select((state) => state.sessionId)),
);

final journalRepositoryProvider = Provider.autoDispose<EntryRepository>((ref) {
  ref.watch(journalSessionIdProvider);
  final source = EntryDataSource(ref.watch(authenticatedDioProvider).request);
  ref.onDispose(source.close);
  return RemoteEntryRepository(source);
});

final journalEntriesProvider = Provider.autoDispose(
  (ref) => JournalEntries(ref.watch(journalRepositoryProvider)),
);

final entryListControllerProvider =
    StateNotifierProvider.autoDispose<EntryListController, EntryListState>((ref) {
      final controller = EntryListController(ref.watch(journalEntriesProvider));
      unawaited(controller.loadMore());
      return controller;
    });

typedef EntryDetailRoute = ({String id, bool Function() isCurrent});

final entryDetailControllerProvider = StateNotifierProvider.autoDispose
    .family<EntryDetailController, EntryDetailState, EntryDetailRoute>(
      (ref, route) {
        final controller = EntryDetailController(
          ref.watch(journalEntriesProvider),
          route.id,
          isRouteCurrent: route.isCurrent,
        )..pausePolling();
        ref.listen(journalSessionIdProvider, (_, _) => controller.leave());
        return controller;
      },
    );

final createEntryControllerProvider =
    StateNotifierProvider.autoDispose<CreateEntryController, CreateEntryState>(
      (ref) => CreateEntryController(ref.watch(journalEntriesProvider)),
    );
