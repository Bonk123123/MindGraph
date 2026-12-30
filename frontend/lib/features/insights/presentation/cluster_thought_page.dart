import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/di/insights_providers.dart';
import '../../../shared/presentation/widgets/app_content.dart';
import '../../../shared/presentation/widgets/app_status.dart';
import '../application/cluster_failure.dart';
import 'l10n/insights_strings.dart';

class ClusterThoughtPage extends ConsumerWidget {
  // The existing cluster route supplies clusterId for backward compatibility.
  const ClusterThoughtPage({
    required this.thoughtId,
    String? clusterId,
    super.key,
  });

  final String thoughtId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = thoughtDetailProvider(thoughtId);
    final state = ref.watch(provider);
    return Localizations.override(
      context: context,
      delegates: const [InsightsStrings.delegate],
      child: Builder(
        builder: (context) {
          final strings = InsightsStrings.of(context);
          return Scaffold(
            appBar: AppBar(title: Text(strings.thought)),
            body: state.when(
              skipLoadingOnRefresh: false,
              loading: () => AppLoading(label: strings.loading),
              error: (failure, _) => AppError(
                title: failure == ClusterFailure.missing
                    ? strings.thoughtMissing
                    : strings.thoughtUnavailable,
                retryLabel: strings.retry,
                onRetry: () => ref.invalidate(provider),
              ),
              data: (thought) => LayoutBuilder(
                builder: (context, constraints) {
                  final theme = Theme.of(context);
                  return ListView(
                    padding: contentPadding(constraints.maxWidth),
                    children: [
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 20,
                            children: [
                              Row(
                                spacing: 12,
                                children: [
                                  AppIconTile(
                                    Icons.lightbulb_outline_rounded,
                                    color: theme.colorScheme.tertiary,
                                  ),
                                  Expanded(
                                    child: Text(
                                      thought.title,
                                      style: theme.textTheme.headlineSmall,
                                    ),
                                  ),
                                ],
                              ),
                              const Divider(height: 1),
                              SelectableText(
                                thought.content,
                                style: theme.textTheme.bodyLarge?.copyWith(
                                  height: 1.65,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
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
