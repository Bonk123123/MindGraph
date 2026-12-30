import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/cognition/presentation/l10n/cognition_strings.dart';
import '../features/insights/presentation/l10n/insights_strings.dart';
import '../features/journal/domain/entry.dart';
import '../features/journal/presentation/l10n/journal_strings.dart';
import '../features/profile/presentation/l10n/profile_strings.dart';
import '../l10n/app_localizations.dart';
import 'di/identity_providers.dart';
import 'di/journal_providers.dart';
import 'di/mind_map_providers.dart';
import 'theme/mind_graph_mark.dart';
import 'workflows/graph_workflow.dart';
import 'workflows/journal_workflow.dart';
import 'workflows/refresh.dart';

class HomePage extends ConsumerStatefulWidget {
  const HomePage({required this.journal, super.key});

  final bool journal;

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  bool _opened = false;

  @override
  Widget build(BuildContext context) {
    // A direct link to a detail page should not load the workspace behind it.
    _opened |= ModalRoute.isCurrentOf(context) == true;
    if (!_opened) return const SizedBox.shrink();

    ref.listen(entryListControllerProvider, (before, after) {
      if (before == null || identical(before.entries, after.entries)) return;
      final pending = {
        for (final entry in before.entries)
          if (entry.status.isProcessing) entry.id,
      };
      if (pending.isNotEmpty &&
          after.entries.any(
            (entry) =>
                entry.status == EntryStatus.processed &&
                pending.contains(entry.id),
          )) {
        ref.read(refreshInsightsProvider)();
      }
    });

    final media = MediaQuery.of(context);
    final editing =
        media.viewInsets.bottom > 0 &&
        media.size.height - media.viewInsets.bottom < 380;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            if (!editing) ...[
              _Header(journal: widget.journal),
              const Divider(height: 1),
            ],
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _WorkspaceTab(
                    active: !widget.journal,
                    child: GraphWorkflow(active: !widget.journal),
                  ),
                  _WorkspaceTab(
                    active: widget.journal,
                    child: JournalWorkflow(active: widget.journal),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// Keep the draft, graph viewport and journal navigator mounted during a switch.
class _WorkspaceTab extends StatelessWidget {
  const _WorkspaceTab({required this.active, required this.child});

  final bool active;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 280);
    return TweenAnimationBuilder<double>(
      duration: duration,
      curve: Curves.easeInOutCubic,
      tween: Tween(end: active ? 1 : 0),
      child: ExcludeFocus(
        excluding: !active,
        child: IgnorePointer(ignoring: !active, child: child),
      ),
      builder: (context, value, child) => Offstage(
        offstage: value == 0,
        child: Opacity(
          opacity: value,
          child: Transform.translate(
            offset: Offset(0, 10 * (1 - value)),
            child: child,
          ),
        ),
      ),
    );
  }
}

class _Header extends ConsumerWidget {
  const _Header({required this.journal});

  final bool journal;

  Future<void> _signOut(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final message = AppLocalizations.of(context).signOutFailed;
    try {
      await ref.read(sessionControllerProvider.notifier).signOut();
    } on IdentityFailure {
      if (messenger.mounted) {
        messenger.showSnackBar(SnackBar(content: Text(message)));
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final strings = AppLocalizations.of(context);
    final colors = theme.colorScheme;
    final loading = journal
        ? ref.watch(entryListControllerProvider.select((s) => s.loading))
        : ref.watch(graphControllerProvider.select((s) => s.busy));
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact =
            constraints.maxWidth < 760 ||
            MediaQuery.textScalerOf(context).scale(16) > 19;
        final tabs = DecoratedBox(
          decoration: BoxDecoration(
            border: Border.all(color: colors.outlineVariant),
            color: colors.surfaceContainerLow,
            borderRadius: BorderRadius.circular(15),
          ),
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: _TabButton(
                    selected: !journal,
                    label: strings.mapTab,
                    icon: Icons.hub_outlined,
                    route: 'graph',
                  ),
                ),
                Flexible(
                  child: _TabButton(
                    selected: journal,
                    label: strings.entriesTab,
                    icon: Icons.notes_rounded,
                    route: 'journal',
                  ),
                ),
              ],
            ),
          ),
        );
        final brand = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const MindGraphMark(),
            if (!compact || constraints.maxWidth >= 320) ...[
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  strings.appTitle,
                  style: compact
                      ? theme.textTheme.titleMedium
                      : theme.textTheme.titleLarge,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ],
        );
        const menuWidth = 292.0;
        final actions = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: JournalStrings.of(context).refresh,
              icon: const Icon(Icons.refresh_rounded),
              onPressed: loading
                  ? null
                  : () {
                      if (journal) {
                        ref
                            .read(entryListControllerProvider.notifier)
                            .refresh();
                      } else {
                        ref.read(graphControllerProvider.notifier).refresh();
                      }
                    },
            ),
            IconButton(
              tooltip: CognitionStrings.of(context).searchThoughts,
              icon: const Icon(Icons.search_rounded),
              onPressed: () => context.pushNamed('thoughtSearch'),
            ),
            const SizedBox(width: 6),
            MenuAnchor(
              alignmentOffset: const Offset(-menuWidth, 8),
              style: MenuStyle(
                alignment: AlignmentDirectional.bottomEnd,
                fixedSize: const WidgetStatePropertyAll(
                  Size.fromWidth(menuWidth),
                ),
                padding: const WidgetStatePropertyAll(EdgeInsets.all(8)),
                backgroundColor: WidgetStatePropertyAll(
                  colors.surfaceContainerHigh,
                ),
                surfaceTintColor: const WidgetStatePropertyAll(
                  Colors.transparent,
                ),
                elevation: const WidgetStatePropertyAll(8),
                shape: WidgetStatePropertyAll(
                  RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                    side: BorderSide(color: colors.surfaceBright),
                  ),
                ),
              ),
              builder: (context, controller, _) {
                final labels = MaterialLocalizations.of(context);
                return IconButton.filledTonal(
                  tooltip: controller.isOpen
                      ? labels.closeButtonTooltip
                      : labels.showMenuTooltip,
                  isSelected: controller.isOpen,
                  style: IconButton.styleFrom(
                    backgroundColor: controller.isOpen
                        ? colors.primaryContainer
                        : colors.surfaceContainerHigh,
                    foregroundColor: controller.isOpen
                        ? colors.primary
                        : colors.onSurface,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(13),
                      side: BorderSide(color: colors.surfaceBright),
                    ),
                  ),
                  icon: const Icon(Icons.menu_rounded),
                  selectedIcon: const Icon(Icons.close_rounded),
                  onPressed: () {
                    if (controller.isOpen) {
                      controller.close();
                    } else {
                      FocusManager.instance.primaryFocus?.unfocus();
                      controller.open();
                    }
                  },
                );
              },
              menuChildren: [
                _MenuAction(
                  icon: Icons.search_rounded,
                  label: CognitionStrings.of(context).searchThoughts,
                  onPressed: () => context.pushNamed('thoughtSearch'),
                ),
                _MenuAction(
                  icon: Icons.workspaces_outline,
                  label: InsightsStrings.of(context).clusters,
                  onPressed: () => context.pushNamed('clusters'),
                ),
                _MenuAction(
                  icon: Icons.person_outline_rounded,
                  label: ProfileStrings.of(context).title,
                  subtitle: ProfileStrings.of(context).settings,
                  onPressed: () => context.pushNamed('profile'),
                ),
                const Divider(height: 17, indent: 10, endIndent: 10),
                _MenuAction(
                  icon: Icons.logout_rounded,
                  label: strings.signOut,
                  destructive: true,
                  onPressed: () => _signOut(context, ref),
                ),
              ],
            ),
          ],
        );
        return Padding(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 12 : 24,
            vertical: 10,
          ),
          child: compact
              ? Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(child: brand),
                        actions,
                      ],
                    ),
                    const SizedBox(height: 6),
                    tabs,
                  ],
                )
              : Row(
                  children: [
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: brand,
                      ),
                    ),
                    tabs,
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: actions,
                      ),
                    ),
                  ],
                ),
        );
      },
    );
  }
}

class _MenuAction extends StatelessWidget {
  const _MenuAction({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.subtitle,
    this.destructive = false,
  });

  final IconData icon;
  final String label;
  final String? subtitle;
  final VoidCallback onPressed;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final accent = destructive ? colors.error : colors.primary;
    return MenuItemButton(
      onPressed: onPressed,
      style: MenuItemButton.styleFrom(
        minimumSize: const Size(0, 52),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        foregroundColor: destructive ? colors.error : colors.onSurface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
      ),
      leadingIcon: Icon(icon, size: 22, color: accent),
      trailingIcon: destructive
          ? null
          : Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: colors.onSurfaceVariant,
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label),
          if (subtitle != null)
            Text(
              subtitle!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
  }
}

class _TabButton extends StatelessWidget {
  const _TabButton({
    required this.selected,
    required this.label,
    required this.icon,
    required this.route,
  });

  final bool selected;
  final String label;
  final IconData icon;
  final String route;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      selected: selected,
      child: TextButton.icon(
        style: TextButton.styleFrom(
          backgroundColor: selected
              ? colors.primaryContainer
              : Colors.transparent,
          foregroundColor: selected
              ? colors.onPrimaryContainer
              : colors.onSurfaceVariant,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(11),
          ),
        ),
        icon: Icon(icon, size: 19),
        label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        onPressed: () {
          if (selected) return;
          FocusManager.instance.primaryFocus?.unfocus();
          context.goNamed(route);
        },
      ),
    );
  }
}
