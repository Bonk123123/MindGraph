import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/failure.dart';
import '../../../shared/presentation/widgets/app_content.dart';
import '../../../shared/presentation/widgets/app_status.dart';
import '../domain/thought.dart';
import 'cognition_controllers.dart';
import 'l10n/cognition_strings.dart';

class ThoughtSearchView extends StatefulWidget {
  const ThoughtSearchView({
    required this.state,
    required this.controller,
    required this.openEntry,
    super.key,
  });

  final AsyncValue<List<SearchHit>>? state;
  final ThoughtSearchController controller;
  final ValueChanged<String> openEntry;

  @override
  State<ThoughtSearchView> createState() => _ThoughtSearchViewState();
}

class _ThoughtSearchViewState extends State<ThoughtSearchView> {
  final _query = TextEditingController();
  SearchMode _mode = SearchMode.hybrid;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _search() => widget.controller.submit(_query.text, _mode);

  @override
  Widget build(BuildContext context) {
    final strings = CognitionStrings.of(context);
    final hits = widget.state?.asData?.value;
    return Scaffold(
      appBar: AppBar(title: Text(strings.thoughtSearch)),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final padding = contentPadding(constraints.maxWidth);
          return CustomScrollView(
            slivers: [
              SliverPadding(
                padding: padding.copyWith(bottom: 20),
                sliver: SliverToBoxAdapter(child: _buildControls(strings)),
              ),
              if (hits != null && hits.isNotEmpty)
                SliverPadding(
                  padding: padding.copyWith(top: 0),
                  sliver: SliverList.builder(
                    itemCount: hits.length,
                    itemBuilder: (context, index) {
                      final thought = hits[index].thought;
                      final theme = Theme.of(context);
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: PreviewCard(
                          title: thought.title,
                          content: thought.content,
                          icon: AppIconTile(switch (thought.type) {
                            ThoughtType.observation =>
                              Icons.visibility_outlined,
                            ThoughtType.belief => Icons.balance_rounded,
                            ThoughtType.question => Icons.help_outline_rounded,
                            ThoughtType.hypothesis => Icons.science_outlined,
                            ThoughtType.emotion =>
                              Icons.favorite_border_rounded,
                            ThoughtType.idea => Icons.lightbulb_outline_rounded,
                            ThoughtType.intention => Icons.flag_outlined,
                          }),
                          metadata: Wrap(
                            spacing: 12,
                            runSpacing: 4,
                            children: [
                              Text(
                                strings.typeLabel(thought.type),
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: theme.colorScheme.primary,
                                ),
                              ),
                              Text(
                                MaterialLocalizations.of(
                                  context,
                                ).formatMediumDate(thought.createdAt.toLocal()),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                          onTap: () => widget.openEntry(thought.entryId),
                        ),
                      );
                    },
                  ),
                )
              else
                SliverPadding(
                  padding: padding.copyWith(top: 0),
                  sliver: SliverToBoxAdapter(child: _buildStatus(strings)),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildControls(CognitionStrings strings) {
    final colors = Theme.of(context).colorScheme;
    final modes = SegmentedButton<SearchMode>(
      showSelectedIcon: false,
      style: SegmentedButton.styleFrom(
        selectedBackgroundColor: colors.primaryContainer,
        selectedForegroundColor: colors.onPrimaryContainer,
        foregroundColor: colors.onSurfaceVariant,
        side: BorderSide(color: colors.outlineVariant),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
      ),
      segments: [
        ButtonSegment(value: SearchMode.hybrid, label: Text(strings.hybrid)),
        ButtonSegment(value: SearchMode.text, label: Text(strings.textSearch)),
      ],
      selected: {_mode},
      onSelectionChanged: (modes) {
        setState(() => _mode = modes.single);
        _search();
      },
    );
    final submit = FilledButton(
      onPressed: _search,
      child: Text(strings.search),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        TextField(
          controller: _query,
          decoration: InputDecoration(
            labelText: strings.searchThoughts,
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: ValueListenableBuilder(
              valueListenable: _query,
              builder: (context, value, _) => value.text.isEmpty
                  ? const SizedBox.shrink()
                  : IconButton(
                      tooltip: MaterialLocalizations.of(
                        context,
                      ).clearButtonTooltip,
                      icon: const Icon(Icons.clear_rounded),
                      onPressed: () {
                        _query.clear();
                        widget.controller.clear();
                      },
                    ),
            ),
          ),
          textInputAction: TextInputAction.search,
          onChanged: (_) => widget.controller.clear(),
          onSubmitted: (_) => _search(),
        ),
        LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth < 520 ||
                MediaQuery.textScalerOf(context).scale(14) > 18) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [modes, submit],
              );
            }
            return Row(
              spacing: 12,
              children: [
                Expanded(child: modes),
                SizedBox(width: 160, child: submit),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _buildStatus(CognitionStrings strings) {
    final state = widget.state;
    if (state == null) {
      return AppEmpty(
        title: strings.searchPrompt,
        icon: Icons.manage_search_rounded,
      );
    }
    return state.when(
      loading: () => AppLoading(label: strings.searching),
      error: (error, _) => AppError(
        title: strings.searchFailed,
        message:
            _mode == SearchMode.hybrid && error == Failure.serviceUnavailable
            ? strings.hybridUnavailable
            : strings.error(error),
        retryLabel: strings.retry,
        onRetry: _search,
      ),
      data: (_) =>
          AppEmpty(title: strings.noMatches, icon: Icons.search_off_rounded),
    );
  }
}
