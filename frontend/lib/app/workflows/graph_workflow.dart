import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/insights/presentation/cluster_pages.dart';
import '../../features/journal/presentation/entry_status_polling.dart';
import '../../features/mind_map/domain/graph.dart';
import '../../features/mind_map/presentation/mind_map_page.dart';
import '../../l10n/app_localizations.dart';
import '../di/insights_providers.dart';
import '../di/journal_providers.dart';
import '../di/mind_map_providers.dart';
import 'entry_composer.dart';

class GraphWorkflow extends ConsumerWidget {
  const GraphWorkflow({required this.active, super.key});

  final bool active;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final node = ref.watch(
      graphControllerProvider.select(
        (state) => state.snapshot.valueOrNull?.graph.nodes[state.selectedId],
      ),
    );
    final processing = ref.watch(
      entryListControllerProvider.select(
        (state) => state.entries.any((entry) => entry.status.isProcessing),
      ),
    );
    final strings = AppLocalizations.of(context);
    return EntryStatusPolling(
      active: active,
      child: Column(
        children: [
          Expanded(
            child: TickerMode(
              enabled: active && (ModalRoute.of(context)?.isCurrent ?? true),
              child: MindMapPage(
                embedded: true,
                emptyMessage: processing ? strings.processingEntry : null,
              ),
            ),
          ),
          _ComposerArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (node != null)
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: FilledButton.icon(
                      icon: const Icon(Icons.open_in_new, size: 18),
                      label: Text(
                        node.type == NodeType.thought
                            ? strings.openThought
                            : strings.openCluster,
                      ),
                      onPressed: () {
                        switch (node.type) {
                          case NodeType.thought:
                            context.pushNamed(
                              'thought',
                              pathParameters: {'thoughtId': node.id},
                            );
                          case NodeType.cluster:
                            context.pushNamed(
                              'cluster',
                              pathParameters: {'clusterId': node.id},
                            );
                        }
                      },
                    ),
                  ),
                ExcludeFocus(
                  excluding: !active || node != null,
                  child: Offstage(
                    offstage: node != null,
                    child: const EntryComposer(),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ComposerArea extends StatelessWidget {
  const _ComposerArea({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return AnimatedSize(
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      alignment: Alignment.bottomCenter,
      child: child,
    );
  }
}

class ClusterWorkflow extends ConsumerWidget {
  const ClusterWorkflow({required this.clusterId, super.key});

  final String clusterId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(clusterDetailProvider(clusterId), (before, after) {
      if (before?.mutating == true &&
          !after.mutating &&
          after.mutationFailure == null) {
        // The cluster controller already reconciled detail and list state.
        if (ref.exists(graphControllerProvider)) {
          ref.read(graphControllerProvider.notifier).requestRefresh();
        }
      }
    });
    return ClusterDetailPage(
      clusterId: clusterId,
      onOpenThought: (context, thoughtId, _) => context.pushNamed(
        'clusterThought',
        pathParameters: {'clusterId': clusterId, 'thoughtId': thoughtId},
      ),
    );
  }
}
