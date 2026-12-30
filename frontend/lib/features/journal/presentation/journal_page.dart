import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/di/journal_providers.dart';
import '../../../shared/presentation/design_system/app_spacing.dart';
import '../../../shared/presentation/widgets/app_content.dart';
import '../../../shared/presentation/widgets/app_status.dart';
import '../../../shared/presentation/widgets/confirm_destructive_action.dart';
import '../application/journal_failure.dart';
import '../domain/entry.dart';
import 'entry_status_polling.dart';
import 'journal_sign_in.dart';
import 'l10n/journal_strings.dart';

class JournalPage extends StatelessWidget {
  const JournalPage({this.embedded = false, this.active = true, super.key});

  final bool embedded;
  final bool active;

  @override
  Widget build(BuildContext context) => Localizations.override(
    context: context,
    delegates: const [JournalStrings.delegate],
    child: _JournalSession(embedded: embedded, active: active),
  );
}

class _JournalSession extends ConsumerWidget {
  const _JournalSession({required this.embedded, required this.active});

  final bool embedded;
  final bool active;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sessionId = ref.watch(journalSessionIdProvider);
    final strings = JournalStrings.of(context);
    if (sessionId == null) {
      return Scaffold(
        appBar: AppBar(title: Text(strings.title)),
        body: const JournalSignIn(),
      );
    }
    final route = ModalRoute.of(context);
    return _JournalRouteVisibility(
      route: route,
      embedded: embedded,
      isCurrent: active && (route?.isCurrent ?? true),
      child: _JournalNavigator(
        key: ObjectKey(sessionId),
        onBack: route?.canPop == true
            ? () => Navigator.of(context).pop()
            : null,
      ),
    );
  }
}

// The journal's nested navigator can stay current behind a root route.
class _JournalRouteVisibility extends InheritedWidget {
  const _JournalRouteVisibility({
    required this.route,
    required this.embedded,
    required this.isCurrent,
    required super.child,
  });

  final ModalRoute<dynamic>? route;
  final bool embedded;
  final bool isCurrent;

  static _JournalRouteVisibility of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_JournalRouteVisibility>()!;

  @override
  bool updateShouldNotify(_JournalRouteVisibility oldWidget) =>
      route != oldWidget.route ||
      embedded != oldWidget.embedded ||
      isCurrent != oldWidget.isCurrent;
}

class _JournalNavigator extends StatefulWidget {
  const _JournalNavigator({super.key, this.onBack});

  final VoidCallback? onBack;

  @override
  State<_JournalNavigator> createState() => _JournalNavigatorState();
}

class _JournalNavigatorState extends State<_JournalNavigator> {
  final _navigatorKey = GlobalKey<NavigatorState>();

  @override
  Widget build(BuildContext context) {
    final active = _JournalRouteVisibility.of(context).isCurrent;
    return NavigatorPopHandler<Object?>(
      enabled: active,
      onPopWithResult: (result) {
        if (active) _navigatorKey.currentState!.maybePop(result);
      },
      child: Navigator(
        key: _navigatorKey,
        onGenerateRoute: (_) => MaterialPageRoute<void>(
          builder: (_) => _EntryListPage(onBack: widget.onBack),
        ),
      ),
    );
  }
}

class _EntryListPage extends ConsumerWidget {
  const _EntryListPage({this.onBack});

  final VoidCallback? onBack;

  Future<void> _openDetail(
    BuildContext context,
    WidgetRef ref,
    String id, {
    bool created = false,
  }) async {
    final journalRoute = _JournalRouteVisibility.of(context).route;
    final list = ref.read(entryListControllerProvider.notifier);
    Entry? latestEntry;
    var missing = false;
    late final MaterialPageRoute<bool> detailRoute;
    final route = (
      id: id,
      isCurrent: () =>
          detailRoute.isCurrent && (journalRoute?.isCurrent ?? true),
    );
    detailRoute = MaterialPageRoute<bool>(
      builder: (_) => _EntryDetailPage(
        route: route,
        onEntryChanged: (entry) {
          latestEntry = entry;
          missing = entry == null;
        },
      ),
    );
    final deleted = await Navigator.of(context).push(detailRoute);
    if (!context.mounted ||
        list != ref.read(entryListControllerProvider.notifier)) {
      return;
    }
    if (deleted == true) {
      await list.refreshAfterDeletion(id);
    } else if (created || missing) {
      await list.refresh();
    } else if (latestEntry case final Entry entry) {
      list.replaceEntry(entry);
    }
  }

  Future<void> _create(BuildContext context, WidgetRef ref) async {
    final entry = await Navigator.of(
      context,
    ).push<Entry>(MaterialPageRoute(builder: (_) => const _EntryEditorPage()));
    if (entry != null && context.mounted) {
      await _openDetail(context, ref, entry.id, created: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(entryListControllerProvider);
    final controller = ref.read(entryListControllerProvider.notifier);
    final visibility = _JournalRouteVisibility.of(context);
    final strings = JournalStrings.of(context);
    final failure = state.failure;
    final page = Scaffold(
      appBar: visibility.embedded
          ? null
          : AppBar(
              title: Text(strings.title),
              leading: onBack == null ? null : BackButton(onPressed: onBack),
              actions: [
                IconButton(
                  tooltip: strings.refresh,
                  onPressed: state.loading ? null : controller.refresh,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
      floatingActionButton: visibility.embedded
          ? null
          : FloatingActionButton(
              onPressed: () => _create(context, ref),
              tooltip: strings.newEntry,
              child: const Icon(Icons.add),
            ),
      body: state.entries.isEmpty
          ? failure != null
                ? AppError(
                    title: strings.error(failure),
                    retryLabel: strings.retry,
                    onRetry: controller.refresh,
                  )
                : state.loading
                ? AppLoading(label: strings.loading)
                : AppEmpty(
                    title: strings.empty,
                    icon: Icons.notes_rounded,
                    message: visibility.embedded ? strings.emptyHint : null,
                  )
          : RefreshIndicator(
              onRefresh: controller.refresh,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 900),
                  child: ListView.builder(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: EdgeInsets.fromLTRB(
                      AppSpacing.medium,
                      AppSpacing.large,
                      AppSpacing.medium,
                      visibility.embedded ? AppSpacing.large : 88,
                    ),
                    itemCount: state.entries.length + 1,
                    itemBuilder: (context, index) {
                      if (index == state.entries.length) {
                        return Padding(
                          padding: const EdgeInsets.all(AppSpacing.medium),
                          child: Column(
                            children: [
                              if (failure != null)
                                _ErrorText(strings.error(failure)),
                              if (state.loading)
                                AppLoading(label: strings.loading)
                              else if (state.hasMore || failure != null)
                                OutlinedButton(
                                  onPressed: failure != null
                                      ? controller.retry
                                      : controller.loadMore,
                                  child: Text(
                                    failure != null
                                        ? strings.retry
                                        : strings.loadMore,
                                  ),
                                ),
                            ],
                          ),
                        );
                      }
                      final entry = state.entries[index];
                      return _EntryTile(
                        entry: entry,
                        onTap: () => _openDetail(context, ref, entry.id),
                      );
                    },
                  ),
                ),
              ),
            ),
    );
    return visibility.embedded
        ? EntryStatusPolling(active: visibility.isCurrent, child: page)
        : page;
  }
}

class _EntryTile extends StatelessWidget {
  const _EntryTile({required this.entry, required this.onTap});

  final Entry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final localizations = MaterialLocalizations.of(context);
    final created = entry.createdAt.toLocal();
    final date = localizations.formatMediumDate(created);
    final time = localizations.formatTimeOfDay(
      TimeOfDay.fromDateTime(created),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    final status = _EntryStatusLabel(status: entry.status);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact =
              constraints.maxWidth < 560 ||
              MediaQuery.textScalerOf(context).scale(14) > 19;
          final timestamp = Text(
            '$date · $time',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          );
          return Material(
            color: colors.surfaceContainer,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: colors.outlineVariant),
            ),
            child: ListTile(
              contentPadding: const EdgeInsets.fromLTRB(20, 8, 16, 8),
              hoverColor: colors.primary.withValues(alpha: 0.07),
              focusColor: colors.primary.withValues(alpha: 0.12),
              title: Text(
                entry.content.value,
                style: theme.textTheme.bodyLarge?.copyWith(height: 1.4),
                maxLines: compact ? 3 : 2,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 8),
                child: compact
                    ? Wrap(
                        spacing: 12,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [timestamp, status],
                      )
                    : timestamp,
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 12,
                children: [
                  if (!compact) status,
                  Icon(Icons.chevron_right, color: colors.onSurfaceVariant),
                ],
              ),
              onTap: onTap,
            ),
          );
        },
      ),
    );
  }
}

class _EntryStatusLabel extends StatelessWidget {
  const _EntryStatusLabel({required this.status});

  final EntryStatus status;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final color = switch (status) {
      EntryStatus.pending => colors.primary,
      EntryStatus.processing => colors.secondary,
      EntryStatus.processed => colors.tertiary,
      EntryStatus.failed =>
        colors.brightness == Brightness.dark
            ? const Color(0xFFFFAE83)
            : colors.error,
      EntryStatus.outdated => colors.onSurfaceVariant,
    };
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 7,
          children: [
            Icon(Icons.circle, size: 7, color: color),
            Flexible(
              child: Text(
                JournalStrings.of(context).status(status),
                style: theme.textTheme.labelMedium?.copyWith(color: color),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EntryDetailPage extends ConsumerStatefulWidget {
  const _EntryDetailPage({required this.route, required this.onEntryChanged});

  final EntryDetailRoute route;
  final ValueChanged<Entry?> onEntryChanged;

  @override
  ConsumerState<_EntryDetailPage> createState() => _EntryDetailPageState();
}

class _EntryDetailPageState extends ConsumerState<_EntryDetailPage> {
  bool _deleting = false;

  Future<void> _edit(Entry entry) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => _EntryEditorPage(entry: entry, route: widget.route),
      ),
    );
  }

  Future<void> _delete() async {
    final route = ModalRoute.of(context);
    final strings = JournalStrings.of(context);
    final confirmed = await confirmDestructiveAction(
      context,
      title: strings.deleteTitle,
      message: strings.deleteMessage,
      cancelLabel: strings.cancel,
      confirmLabel: strings.delete,
    );
    if (!confirmed || !mounted || route?.isCurrent != true || _deleting) {
      return;
    }
    final controller = ref.read(
      entryDetailControllerProvider(widget.route).notifier,
    );
    setState(() => _deleting = true);
    try {
      final deleted = await controller.delete();
      if (deleted && mounted && route != null && route.isActive) {
        final navigator = Navigator.of(context);
        if (route.isCurrent) {
          navigator.pop(true);
        } else {
          navigator.removeRoute(route, true);
        }
      }
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = entryDetailControllerProvider(widget.route);
    final state = ref.watch(provider);
    ref.listen(provider.select((state) => (state.entry, state.failure)), (
      _,
      result,
    ) {
      final (entry, failure) = result;
      if (entry != null || failure == JournalFailure.notFound) {
        widget.onEntryChanged(entry);
      }
    });
    final controller = ref.read(provider.notifier);
    final detailIsCurrent = ModalRoute.isCurrentOf(context) == true;
    final journalIsCurrent = _JournalRouteVisibility.of(context).isCurrent;
    if (detailIsCurrent && journalIsCurrent) {
      controller.resumePolling();
    } else {
      controller.pausePolling();
    }
    final strings = JournalStrings.of(context);
    final entry = state.entry;
    final failure = state.failure;
    return PopScope<bool>(
      canPop: !_deleting,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) controller.leave();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(strings.entry),
          actions: [
            if (entry != null) ...[
              IconButton(
                tooltip: strings.refresh,
                onPressed: state.busy ? null : controller.refresh,
                icon: const Icon(Icons.refresh),
              ),
              IconButton(
                tooltip: strings.editEntry,
                onPressed: state.busy ? null : () => _edit(entry),
                icon: const Icon(Icons.edit_outlined),
              ),
              IconButton(
                tooltip: strings.delete,
                onPressed: state.busy ? null : _delete,
                icon: const Icon(Icons.delete_outline),
              ),
            ],
          ],
        ),
        body: entry == null
            ? failure == null
                  ? AppLoading(label: strings.loading)
                  : AppError(
                      title: strings.error(failure),
                      retryLabel: strings.retry,
                      onRetry: controller.refresh,
                    )
            : LayoutBuilder(
                builder: (context, constraints) => ListView(
                  padding: contentPadding(constraints.maxWidth),
                  children: [
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: _EntryStatusLabel(status: entry.status),
                    ),
                    if (state.busy) const LinearProgressIndicator(),
                    if (failure != null && failure is! InvalidEntryContent)
                      _ErrorText(strings.error(failure)),
                    if (entry.status == EntryStatus.failed)
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: OutlinedButton(
                          onPressed: state.busy ? null : controller.retry,
                          child: Text(strings.retryProcessing),
                        ),
                      ),
                    const SizedBox(height: AppSpacing.medium),
                    SelectableText(
                      entry.content.value,
                      style: Theme.of(
                        context,
                      ).textTheme.bodyLarge?.copyWith(height: 1.65),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}

class _EntryEditorPage extends ConsumerStatefulWidget {
  const _EntryEditorPage({this.entry, this.route});

  final Entry? entry;
  final EntryDetailRoute? route;

  @override
  ConsumerState<_EntryEditorPage> createState() => _EntryEditorPageState();
}

class _EntryEditorPageState extends ConsumerState<_EntryEditorPage> {
  late final _draft = TextEditingController(text: widget.entry?.content.value);
  Entry? _createdEntry;
  bool _saved = false;

  @override
  void dispose() {
    _draft.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saved) return;
    final editorRoute = ModalRoute.of(context);
    final route = widget.route;
    Entry? created;
    if (route == null) {
      created = await ref
          .read(createEntryControllerProvider.notifier)
          .submit(_draft.text);
      if (created == null) return;
    } else {
      final saved = await ref
          .read(entryDetailControllerProvider(route).notifier)
          .update(_draft.text);
      if (!saved) return;
    }
    if (mounted && editorRoute?.isActive == true) {
      setState(() {
        _createdEntry = created;
        _saved = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = JournalStrings.of(context);
    final route = widget.route;
    final (bool saving, Object? failure) = switch (route) {
      null => ref.watch(
        createEntryControllerProvider.select(
          (state) => (state.submitting, state.failure),
        ),
      ),
      final EntryDetailRoute detail => ref.watch(
        entryDetailControllerProvider(
          detail,
        ).select((state) => (state.busy, state.failure)),
      ),
    };
    // Rebuild when either navigator uncovers the editor.
    final editorIsCurrent = ModalRoute.isCurrentOf(context) == true;
    final journal = _JournalRouteVisibility.of(context);
    if (_saved && editorIsCurrent && journal.isCurrent) {
      final editorRoute = ModalRoute.of(context);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            editorRoute?.isCurrent == true &&
            (journal.route?.isCurrent ?? true)) {
          Navigator.of(context).pop(_createdEntry);
        }
      });
    }
    final submitting = saving || _saved;
    return PopScope(
      canPop: !submitting,
      child: Scaffold(
        appBar: AppBar(
          title: Text(route == null ? strings.newEntry : strings.editEntry),
        ),
        body: LayoutBuilder(
          builder: (context, constraints) => ListView(
            padding: contentPadding(constraints.maxWidth),
            children: [
              TextField(
                controller: _draft,
                readOnly: submitting,
                minLines: 5,
                maxLines: 12,
                keyboardType: TextInputType.multiline,
                decoration: InputDecoration(labelText: strings.content),
              ),
              if (failure != null) _ErrorText(strings.error(failure)),
              const SizedBox(height: AppSpacing.medium),
              FilledButton(
                onPressed: submitting ? null : _save,
                child: Text(submitting ? strings.saving : strings.save),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ErrorText extends StatelessWidget {
  const _ErrorText(this.message);

  final String message;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Text(
      message,
      style: TextStyle(color: Theme.of(context).colorScheme.error),
    ),
  );
}
