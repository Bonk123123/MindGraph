import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/cognition/presentation/l10n/cognition_strings.dart';
import '../../features/journal/domain/entry.dart';
import '../../features/journal/presentation/entry_detail_controller.dart';
import '../../features/journal/presentation/journal_page.dart';
import '../di/cognition_providers.dart';
import '../di/journal_providers.dart';
import 'refresh.dart';

/// The journal owns its nested navigator. Observe its active detail controller
/// so the app can offer a link without duplicating the journal's polling.
class JournalWorkflow extends ConsumerStatefulWidget {
  const JournalWorkflow({required this.active, super.key});

  final bool active;

  @override
  ConsumerState<JournalWorkflow> createState() => _JournalWorkflowState();
}

class _JournalWorkflowState extends ConsumerState<JournalWorkflow> {
  final _detail = ValueNotifier<EntryDetailState?>(null);
  EntryDetailController? _active;
  EntryDetailRoute? _route;

  late final _detailOverride = entryDetailControllerProvider.overrideWith((
    ref,
    route,
  ) {
    final controller = EntryDetailController(
      ref.watch(journalEntriesProvider),
      route.id,
      isRouteCurrent: route.isCurrent,
    )..pausePolling();
    ref.listen(journalSessionIdProvider, (_, _) => controller.leave());
    _active = controller;
    _route = route;
    EntryDetailState? previous;
    final remove = controller.addListener((next) {
      if (controller != _active || !mounted) return;
      final before = previous;
      previous = next;
      final entry = next.entry;
      // A detail read can finish processing before the next list poll.
      // Publish the result once through the shared list, even on first read.
      if (entry != null && !next.busy && next.failure == null) {
        ref.read(entryListControllerProvider.notifier).replaceEntry(entry);
      }
      final saved =
          before?.busy == true &&
          !next.busy &&
          next.failure == null &&
          !identical(before?.entry, entry);
      // A pending edit removes the badge's subscription. When processing
      // completes, the badge starts a fresh read for the new version.
      if (saved && entry?.status == EntryStatus.processed) {
        ref.invalidate(entryThoughtsControllerProvider(route.id));
      }
      if (saved) {
        ref.read(refreshInsightsProvider)();
      }
      _detail.value = next;
    }, fireImmediately: false);
    ref.onDispose(() {
      remove();
      if (_active != controller) return;
      _active = null;
      _route = null;
      scheduleMicrotask(() {
        if (mounted && _active == null) _detail.value = null;
      });
    });
    return controller;
  });

  @override
  void dispose() {
    _detail.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: ProviderScope(
        overrides: [_detailOverride],
        child: JournalPage(embedded: true, active: widget.active),
      ),
      bottomNavigationBar: ValueListenableBuilder<EntryDetailState?>(
        valueListenable: _detail,
        builder: (context, state, _) {
          final entry = state?.entry;
          if (entry == null) return const SizedBox.shrink();
          return SafeArea(
            minimum: const EdgeInsets.all(12),
            child: _ThoughtsLink(
              entry: entry,
              onOpen: state!.busy
                  ? null
                  : () {
                      if (_route?.isCurrent() != true) return;
                      context.pushNamed(
                        'entryThoughts',
                        pathParameters: {'entryId': entry.id},
                      );
                    },
            ),
          );
        },
      ),
    );
  }
}

class _ThoughtsLink extends ConsumerWidget {
  const _ThoughtsLink({required this.entry, required this.onOpen});

  final Entry entry;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final label = CognitionStrings.of(context).openEntryThoughts;
    final count = entry.status == EntryStatus.processed
        ? ref.watch(
            entryThoughtsControllerProvider(
              entry.id,
            ).select((state) => state.asData?.value.thoughts.length),
          )
        : null;
    return FilledButton.icon(
      icon: const Icon(Icons.lightbulb_outline),
      label: Text(count == null ? label : '$label ($count)'),
      onPressed: onOpen,
    );
  }
}
