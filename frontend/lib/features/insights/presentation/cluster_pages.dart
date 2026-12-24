import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/di/insights_providers.dart';
import '../../../shared/presentation/design_system/app_spacing.dart';
import '../../../shared/presentation/widgets/app_status.dart';
import '../../../shared/presentation/widgets/confirm_destructive_action.dart';
import '../application/cluster_failure.dart';
import '../domain/cluster.dart';
import '../domain/cluster_changes.dart';
import 'cluster_detail_controller.dart';
import 'cluster_editor.dart';
import 'l10n/insights_strings.dart';

typedef OpenClusterThought =
    void Function(BuildContext context, String thoughtId, String entryId);

class ClusterListPage extends ConsumerWidget {
  const ClusterListPage({required OpenClusterThought onOpenThought, super.key})
    : _onOpenThought = onOpenThought,
      _onOpenCluster = null;

  const ClusterListPage.routed({
    required void Function(BuildContext context, String clusterId) onOpenCluster,
    super.key,
  }) : _onOpenCluster = onOpenCluster,
       _onOpenThought = null;

  final OpenClusterThought? _onOpenThought;
  final void Function(BuildContext context, String clusterId)? _onOpenCluster;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final clusters = ref.watch(clusterListProvider);
    return Localizations.override(
      context: context,
      delegates: const [InsightsStrings.delegate],
      child: Builder(
        builder: (context) {
          final strings = InsightsStrings.of(context);
          void reload() => ref.invalidate(clusterListProvider);

          return Scaffold(
            appBar: AppBar(
              title: Text(strings.clusters),
              actions: [
                IconButton(
                  tooltip: strings.retry,
                  onPressed: clusters.isLoading ? null : reload,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            body: clusters.when(
              skipLoadingOnRefresh: false,
              loading: () => AppLoading(label: strings.loading),
              error: (error, _) => _readError(strings, error, reload),
              data: (items) => items.isEmpty
                  ? AppEmpty(title: strings.empty)
                  : ListView.builder(
                      itemCount: items.length,
                      itemBuilder: (context, index) {
                        final cluster = items[index];
                        return ListTile(
                          title: Text(cluster.title),
                          subtitle: Text(
                            cluster.description,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () {
                            final openCluster = _onOpenCluster;
                            if (openCluster != null) {
                              openCluster(context, cluster.id);
                              return;
                            }
                            Navigator.of(context).push<void>(
                              MaterialPageRoute(
                                builder: (_) => ClusterDetailPage(
                                  clusterId: cluster.id,
                                  onOpenThought: _onOpenThought!,
                                ),
                              ),
                            );
                          },
                        );
                      },
                    ),
            ),
          );
        },
      ),
    );
  }
}

class ClusterDetailPage extends ConsumerWidget {
  const ClusterDetailPage({
    required this.clusterId,
    required this.onOpenThought,
    super.key,
  });

  final String clusterId;
  final OpenClusterThought onOpenThought;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(clusterDetailProvider(clusterId));
    final controller = ref.watch(clusterDetailProvider(clusterId).notifier);
    return Localizations.override(
      context: context,
      delegates: const [InsightsStrings.delegate],
      child: Builder(
        builder: (context) {
          final strings = InsightsStrings.of(context);
          return PopScope(
            canPop: !state.mutating,
            child: Scaffold(
              appBar: AppBar(
                title: Text(strings.cluster),
                actions: [
                  IconButton(
                    tooltip: strings.retry,
                    onPressed: state.mutating || state.members.isLoading
                        ? null
                        : controller.reload,
                    icon: const Icon(Icons.refresh),
                  ),
                ],
              ),
              body: state.cluster.when(
                loading: () => AppLoading(label: strings.loading),
                error: (error, _) =>
                    _readError(strings, error, controller.reload),
                data: (cluster) => _ClusterDetailContent(
                  cluster: cluster,
                  state: state,
                  controller: controller,
                  onOpenThought: onOpenThought,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _ClusterDetailContent extends StatelessWidget {
  const _ClusterDetailContent({
    required this.cluster,
    required this.state,
    required this.controller,
    required this.onOpenThought,
  });

  final Cluster cluster;
  final ClusterDetailState state;
  final ClusterDetailController controller;
  final OpenClusterThought onOpenThought;

  @override
  Widget build(BuildContext context) {
    final strings = InsightsStrings.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final importance = NumberFormat.decimalPercentPattern(
      locale: locale,
      decimalDigits: 1,
    ).format(cluster.importance);
    final canMutate = !state.mutating && !state.members.isLoading;
    final members = state.members.valueOrNull ?? const <ClusterMembership>[];
    return ListView.builder(
      itemCount: members.isEmpty ? 2 : members.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Padding(
            padding: const EdgeInsets.all(AppSpacing.large),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppSpacing.medium,
              children: [
                Text(
                  cluster.title,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                Text(cluster.description),
                Text('${strings.importance} · $importance'),
                Wrap(
                  spacing: AppSpacing.small,
                  runSpacing: AppSpacing.small,
                  children: [
                    OutlinedButton(
                      onPressed: canMutate
                          ? () => _edit(context, strings)
                          : null,
                      child: Text(strings.edit),
                    ),
                    TextButton(
                      onPressed: canMutate
                          ? () => _delete(context, strings)
                          : null,
                      child: Text(strings.delete),
                    ),
                  ],
                ),
                if (state.mutating)
                  LinearProgressIndicator(semanticsLabel: strings.loading),
                if (state.mutationFailure case final failure?)
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      failure == ClusterFailure.rejected
                          ? strings.rejected
                          : strings.writeUnavailable,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                Text(
                  strings.members,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ],
            ),
          );
        }
        if (members.isEmpty) {
          return state.members.when(
            loading: () => AppLoading(label: strings.loading),
            error: (_, _) => AppError(
              title: strings.membersUnavailable,
              retryLabel: strings.retry,
              onRetry: controller.reload,
            ),
            data: (_) => AppEmpty(title: strings.noMembers),
          );
        }
        final member = members[index - 1];
        return ListTile(
          title: Text(member.title),
          subtitle: Text(
            member.content,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          onTap: state.mutating
              ? null
              : () => onOpenThought(context, member.thoughtId, member.entryId),
          trailing: IconButton(
            tooltip: strings.remove,
            icon: const Icon(Icons.link_off),
            onPressed: canMutate
                ? () => _remove(context, strings, member)
                : null,
          ),
        );
      },
    );
  }

  Future<void> _edit(BuildContext context, InsightsStrings strings) async {
    final changes = await showDialog<ClusterChanges>(
      context: context,
      builder: (_) => ClusterEditor(cluster: cluster, strings: strings),
    );
    if (changes != null && context.mounted) await controller.update(changes);
  }

  Future<void> _delete(BuildContext context, InsightsStrings strings) async {
    final confirmed = await confirmDestructiveAction(
      context,
      title: strings.delete,
      message: strings.deleteMessage,
      cancelLabel: strings.cancel,
      confirmLabel: strings.delete,
    );
    if (confirmed && context.mounted) await controller.delete();
  }

  Future<void> _remove(
    BuildContext context,
    InsightsStrings strings,
    ClusterMembership member,
  ) async {
    final confirmed = await confirmDestructiveAction(
      context,
      title: strings.remove,
      message: strings.removeMessage,
      cancelLabel: strings.cancel,
      confirmLabel: strings.remove,
    );
    if (confirmed && context.mounted) {
      await controller.removeMember(member.thoughtId);
    }
  }
}

Widget _readError(InsightsStrings strings, Object error, VoidCallback retry) =>
    AppError(
      title: error == ClusterFailure.missing
          ? strings.missing
          : strings.unavailable,
      retryLabel: strings.retry,
      onRetry: retry,
    );
