import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/failure.dart';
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
      body: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.all(16),
            sliver: SliverToBoxAdapter(child: _buildControls(strings)),
          ),
          if (hits != null && hits.isNotEmpty)
            SliverList.builder(
              itemCount: hits.length,
              itemBuilder: (context, index) {
                final thought = hits[index].thought;
                return ListTile(
                  title: Text(thought.title),
                  subtitle: Text(
                    thought.content,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => widget.openEntry(thought.entryId),
                );
              },
            )
          else
            SliverToBoxAdapter(child: _buildStatus(strings)),
        ],
      ),
    );
  }

  Widget _buildControls(CognitionStrings strings) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        TextField(
          controller: _query,
          decoration: InputDecoration(labelText: strings.searchThoughts),
          textInputAction: TextInputAction.search,
          onChanged: (_) => widget.controller.clear(),
          onSubmitted: (_) => _search(),
        ),
        SegmentedButton<SearchMode>(
          segments: [
            ButtonSegment(value: SearchMode.hybrid, label: Text(strings.hybrid)),
            ButtonSegment(
              value: SearchMode.text,
              label: Text(strings.textSearch),
            ),
          ],
          selected: {_mode},
          onSelectionChanged: (modes) {
            setState(() => _mode = modes.single);
            _search();
          },
        ),
        FilledButton(onPressed: _search, child: Text(strings.search)),
      ],
    );
  }

  Widget _buildStatus(CognitionStrings strings) {
    final state = widget.state;
    if (state == null) {
      return AppEmpty(title: strings.searchPrompt);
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
      data: (_) => AppEmpty(title: strings.noMatches),
    );
  }
}
