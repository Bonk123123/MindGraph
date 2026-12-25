import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/di/insights_providers.dart';
import '../../../shared/presentation/design_system/app_spacing.dart';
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
              data: (thought) => ListView(
                padding: const EdgeInsets.all(AppSpacing.large),
                children: [
                  Text(
                    thought.title,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: AppSpacing.medium),
                  SelectableText(thought.content),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
