import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/presentation/widgets/app_status.dart';
import '../../../shared/presentation/widgets/confirm_destructive_action.dart';
import '../application/cognition_actions.dart';
import '../domain/thought.dart';
import 'cognition_controllers.dart';
import 'l10n/cognition_strings.dart';
import 'thought_editor.dart';

class EntryThoughtsView extends StatefulWidget {
  const EntryThoughtsView({
    required this.state,
    required this.controller,
    required this.openSearch,
    super.key,
  });

  final AsyncValue<EntryThoughts> state;
  final EntryThoughtsController controller;
  final VoidCallback openSearch;

  @override
  State<EntryThoughtsView> createState() => _EntryThoughtsViewState();
}

class _EntryThoughtsViewState extends State<EntryThoughtsView> {
  bool _busy = false;
  DialogRoute<void>? _editor;

  @override
  void didUpdateWidget(covariant EntryThoughtsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      _closeEditor();
    }
  }

  @override
  void dispose() {
    _closeEditor();
    super.dispose();
  }

  void _closeEditor() {
    final editor = _editor;
    if (editor == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final navigator = editor.navigator;
      if (navigator != null && navigator.mounted && editor.isActive) {
        navigator.removeRoute(editor);
      }
    });
  }

  Future<void> _perform(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(CognitionStrings.of(context).error(error))),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _edit(EntrySource source, [Thought? thought]) async {
    final controller = widget.controller;
    var refresh = false;
    final navigator = Navigator.of(context, rootNavigator: true);
    final editor = DialogRoute<void>(
      context: context,
      barrierDismissible: false,
      themes: InheritedTheme.capture(from: context, to: navigator.context),
      builder: (context) => Localizations.override(
        context: context,
        delegates: const [CognitionStrings.delegate],
        child: ThoughtEditor(
          source: source,
          thought: thought,
          onCreate: (span, title, content, type) async {
            try {
              await controller.create(source, span, title, content, type);
            } on CognitionFailure {
              refresh = true;
              rethrow;
            }
          },
          onUpdate: (changes) => controller.update(thought!.id, changes),
        ),
      ),
    );
    _editor = editor;
    try {
      await navigator.push(editor);
    } finally {
      _editor = null;
    }
    if (refresh && mounted && identical(controller, widget.controller)) {
      await controller.refresh();
    }
  }

  Future<void> _delete(Thought thought) async {
    final controller = widget.controller;
    final strings = CognitionStrings.of(context);
    final confirmed = await confirmDestructiveAction(
      context,
      title: strings.deleteThought,
      message: strings.deleteWarning,
      cancelLabel: strings.cancel,
      confirmLabel: strings.delete,
    );
    if (confirmed && mounted && identical(controller, widget.controller)) {
      await controller.delete(thought.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = CognitionStrings.of(context);
    final entry = widget.state.asData?.value;
    return Scaffold(
      appBar: AppBar(
        title: Text(strings.entryThoughts),
        actions: [
          IconButton(
            tooltip: strings.refreshThoughts,
            onPressed: _busy ? null : widget.controller.refresh,
            icon: const Icon(Icons.refresh),
          ),
          IconButton(
            tooltip: strings.searchThoughts,
            onPressed: _busy ? null : widget.openSearch,
            icon: const Icon(Icons.search),
          ),
        ],
      ),
      floatingActionButton: entry == null
          ? null
          : FloatingActionButton.extended(
              onPressed: _busy
                  ? null
                  : () => _perform(() => _edit(entry.source)),
              icon: const Icon(Icons.add),
              label: Text(strings.addThought),
            ),
      body: widget.state.when(
        loading: () => AppLoading(label: strings.loadingThoughts),
        error: (error, _) => AppError(
          title: strings.entryLoadFailed,
          message: strings.error(error),
          retryLabel: strings.retry,
          onRetry: widget.controller.refresh,
        ),
        data: (entry) {
          final extractionStatus = strings.extractionStatus(
            entry.source.processingStatus,
          );
          if (entry.thoughts.isEmpty) {
            if (entry.source.processingStatus == EntryProcessingStatus.failed) {
              return AppError(
                title: extractionStatus!,
                retryLabel: strings.refreshThoughts,
                onRetry: widget.controller.refresh,
              );
            }
            return AppEmpty(
              title: extractionStatus ?? strings.noEntryThoughts,
              message: extractionStatus == null
                  ? strings.addManually
                  : strings.refreshStatus,
            );
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
            children: [
              for (final (origin, heading) in [
                (ThoughtOrigin.ai, strings.extractedThoughts),
                (ThoughtOrigin.manual, strings.manualThoughts),
              ]) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    heading,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                if (origin == ThoughtOrigin.ai && extractionStatus != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Semantics(
                      liveRegion: true,
                      child: Text(extractionStatus),
                    ),
                  ),
                for (final thought in entry.thoughts.where(
                  (item) => item.origin == origin,
                ))
                  _card(entry, thought),
                if ((origin != ThoughtOrigin.ai || extractionStatus == null) &&
                    !entry.thoughts.any((thought) => thought.origin == origin))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      origin == ThoughtOrigin.ai
                          ? strings.noExtractedThoughts
                          : strings.noManualThoughts,
                    ),
                  ),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _card(EntryThoughts entry, Thought thought) {
    final strings = CognitionStrings.of(context);
    final source = entry.source;
    final excerpt = source.excerptFor(
      thought,
      manualSourceVerified: entry.verifiedManualSourceIds.contains(thought.id),
    );
    final colors = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            Text(thought.title, style: Theme.of(context).textTheme.titleMedium),
            Text(strings.thoughtMetadata(thought)),
            SelectableText(thought.content),
            if (excerpt != null)
              SelectableText(
                excerpt,
                style: TextStyle(backgroundColor: colors.secondaryContainer),
              ),
            Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                PopupMenuButton<ReviewStatus>(
                  enabled: !_busy,
                  onSelected: (status) => _perform(
                    () => widget.controller.update(
                      thought.id,
                      ThoughtChanges(reviewStatus: status),
                    ),
                  ),
                  itemBuilder: (context) => [
                    for (final status in ReviewStatus.values)
                      if (status != thought.reviewStatus)
                        PopupMenuItem(
                          value: status,
                          child: Text(strings.reviewLabel(status)),
                        ),
                  ],
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text(strings.review),
                  ),
                ),
                TextButton(
                  onPressed: _busy
                      ? null
                      : () => _perform(() => _edit(source, thought)),
                  child: Text(strings.edit),
                ),
                TextButton(
                  onPressed: _busy
                      ? null
                      : () => _perform(() => _delete(thought)),
                  child: Text(strings.delete),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
