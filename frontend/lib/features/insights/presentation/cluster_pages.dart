import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/di/insights_providers.dart';
import '../../../shared/presentation/design_system/app_spacing.dart';
import '../../../shared/presentation/widgets/app_content.dart';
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
    required void Function(BuildContext context, String clusterId)
    onOpenCluster,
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
                  tooltip: strings.refresh,
                  onPressed: clusters.isLoading ? null : reload,
                  icon: const Icon(Icons.refresh_rounded),
                ),
              ],
            ),
            body: clusters.when(
              skipLoadingOnRefresh: false,
              loading: () => AppLoading(label: strings.loading),
              error: (error, _) => _readError(strings, error, reload),
              data: (items) => items.isEmpty
                  ? AppEmpty(
                      title: strings.empty,
                      icon: Icons.workspaces_outline,
                    )
                  : LayoutBuilder(
                      builder: (context, constraints) {
                        final columns = constraints.maxWidth >= 800 ? 2 : 1;
                        return ListView.builder(
                          padding: contentPadding(
                            constraints.maxWidth,
                            maxWidth: 1000,
                          ),
                          itemCount: (items.length / columns).ceil(),
                          itemBuilder: (context, row) {
                            final start = row * columns;
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 16),
                              child: IntrinsicHeight(
                                child: Row(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  spacing: 16,
                                  children: [
                                    for (
                                      var i = start;
                                      i < start + columns;
                                      i++
                                    )
                                      Expanded(
                                        child: i >= items.length
                                            ? const SizedBox.shrink()
                                            : _ClusterCard(
                                                cluster: items[i],
                                                onTap: () =>
                                                    _open(context, items[i].id),
                                              ),
                                      ),
                                  ],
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

  void _open(BuildContext context, String id) {
    final openCluster = _onOpenCluster;
    if (openCluster != null) {
      openCluster(context, id);
      return;
    }
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) =>
            ClusterDetailPage(clusterId: id, onOpenThought: _onOpenThought!),
      ),
    );
  }
}

class _ClusterCard extends StatelessWidget {
  const _ClusterCard({required this.cluster, required this.onTap});

  final Cluster cluster;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        hoverColor: colors.primary.withValues(alpha: 0.07),
        focusColor: colors.primary.withValues(alpha: 0.12),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              Row(
                spacing: 12,
                children: [
                  const AppIconTile(Icons.workspaces_outline),
                  Expanded(
                    child: Text(
                      cluster.title,
                      style: theme.textTheme.titleMedium,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: colors.onSurfaceVariant,
                  ),
                ],
              ),
              Expanded(
                child: Text(
                  cluster.description,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
              _Importance(value: cluster.importance),
            ],
          ),
        ),
      ),
    );
  }
}

class _Importance extends StatelessWidget {
  const _Importance({required this.value});

  final double value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final locale = Localizations.localeOf(context).toLanguageTag();
    final percent = NumberFormat.decimalPercentPattern(
      locale: locale,
      decimalDigits: 1,
    ).format(value);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                InsightsStrings.of(context).importance,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
            Text(
              percent,
              style: theme.textTheme.labelMedium?.copyWith(
                color: colors.primary,
              ),
            ),
          ],
        ),
        ExcludeSemantics(
          child: LinearProgressIndicator(
            value: value,
            minHeight: 5,
            borderRadius: BorderRadius.circular(5),
            backgroundColor: colors.surfaceContainerHighest,
            color: colors.primary,
          ),
        ),
      ],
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
                    tooltip: strings.refresh,
                    onPressed: state.mutating || state.members.isLoading
                        ? null
                        : controller.reload,
                    icon: const Icon(Icons.refresh_rounded),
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
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final canMutate = !state.mutating && !state.members.isLoading;
    final members = state.members.valueOrNull ?? const <ClusterMembership>[];
    return LayoutBuilder(
      builder: (context, constraints) => ListView.builder(
        padding: contentPadding(constraints.maxWidth),
        itemCount: members.isEmpty ? 2 : members.length + 1,
        itemBuilder: (context, index) {
          if (index == 0) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppSpacing.medium,
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 16,
                      children: [
                        Row(
                          spacing: 12,
                          children: [
                            const AppIconTile(Icons.workspaces_outline),
                            Expanded(
                              child: Text(
                                cluster.title,
                                style: theme.textTheme.headlineSmall,
                              ),
                            ),
                          ],
                        ),
                        Text(
                          cluster.description,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        _Importance(value: cluster.importance),
                        Wrap(
                          spacing: AppSpacing.small,
                          runSpacing: AppSpacing.small,
                          children: [
                            OutlinedButton.icon(
                              icon: const Icon(Icons.edit_outlined, size: 18),
                              onPressed: canMutate
                                  ? () => _edit(context, strings)
                                  : null,
                              label: Text(strings.edit),
                            ),
                            TextButton(
                              style: TextButton.styleFrom(
                                foregroundColor: colors.error,
                              ),
                              onPressed: canMutate
                                  ? () => _delete(context, strings)
                                  : null,
                              child: Text(strings.delete),
                            ),
                          ],
                        ),
                        if (state.mutating)
                          LinearProgressIndicator(
                            semanticsLabel: strings.loading,
                          ),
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
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 8, bottom: 12),
                  child: Row(
                    spacing: 10,
                    children: [
                      Expanded(
                        child: Text(
                          strings.members,
                          style: theme.textTheme.titleMedium,
                        ),
                      ),
                      if (state.members.hasValue)
                        Text(
                          '${members.length}',
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: colors.tertiary,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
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
              data: (_) => AppEmpty(
                title: strings.noMembers,
                icon: Icons.lightbulb_outline_rounded,
              ),
            );
          }
          final member = members[index - 1];
          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: PreviewCard(
              title: member.title,
              content: member.content,
              icon: AppIconTile(
                Icons.lightbulb_outline_rounded,
                color: colors.tertiary,
              ),
              onTap: state.mutating
                  ? null
                  : () => onOpenThought(
                      context,
                      member.thoughtId,
                      member.entryId,
                    ),
              trailing: IconButton(
                tooltip: strings.remove,
                icon: const Icon(Icons.link_off_rounded),
                onPressed: canMutate
                    ? () => _remove(context, strings, member)
                    : null,
              ),
            ),
          );
        },
      ),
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
