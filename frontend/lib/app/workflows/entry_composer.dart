import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/journal/presentation/l10n/journal_strings.dart';
import '../../l10n/app_localizations.dart';
import '../di/journal_providers.dart';
import 'refresh.dart';

class EntryComposer extends ConsumerStatefulWidget {
  const EntryComposer({super.key});

  @override
  ConsumerState<EntryComposer> createState() => _EntryComposerState();
}

class _EntryComposerState extends ConsumerState<EntryComposer> {
  final _draft = TextEditingController();
  final _focus = FocusNode();

  @override
  void dispose() {
    _draft.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_draft.text.trim().isEmpty) return;
    final entry = await ref
        .read(createEntryControllerProvider.notifier)
        .submit(_draft.text);
    if (!mounted || entry == null) return;
    final list = ref.read(entryListControllerProvider.notifier);
    // The initial list and graph can finish in either order while sending.
    if (ref
        .read(entryListControllerProvider)
        .entries
        .any((item) => item.id == entry.id && !item.status.isProcessing)) {
      ref.read(refreshInsightsProvider)();
    } else {
      list.addCreated(entry);
    }
    _draft.clear();
    _focus.unfocus();
    final strings = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(strings.savedEntry),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final state = ref.watch(createEntryControllerProvider);
    final failure = state.failure;
    final media = MediaQuery.of(context);
    final available = media.size.height - media.viewInsets.bottom;
    final compact = available < 360;
    return Padding(
      padding: compact
          ? const EdgeInsets.all(8)
          : const EdgeInsets.fromLTRB(14, 12, 14, 20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (failure != null)
              Semantics(
                liveRegion: true,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    JournalStrings.of(context).error(failure),
                    style: TextStyle(color: colors.error),
                  ),
                ),
              ),
            ListenableBuilder(
              listenable: _focus,
              builder: (context, child) => AnimatedContainer(
                duration: media.disableAnimations
                    ? Duration.zero
                    : const Duration(milliseconds: 200),
                curve: Curves.easeOutCubic,
                decoration: BoxDecoration(
                  color: colors.surfaceContainer,
                  border: Border.all(
                    width: _focus.hasFocus ? 1.5 : 1,
                    color: _focus.hasFocus
                        ? colors.primary
                        : colors.surfaceBright,
                  ),
                  borderRadius: BorderRadius.circular(22),
                  boxShadow: [
                    BoxShadow(
                      color: _focus.hasFocus
                          ? colors.primary.withValues(alpha: 0.12)
                          : Colors.black.withValues(alpha: 0.18),
                      blurRadius: 18,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: child,
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 8, 8, 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: CallbackShortcuts(
                        bindings: {
                          const SingleActivator(
                            LogicalKeyboardKey.enter,
                            control: true,
                          ): _submit,
                          const SingleActivator(
                            LogicalKeyboardKey.enter,
                            meta: true,
                          ): _submit,
                        },
                        child: TextField(
                          controller: _draft,
                          focusNode: _focus,
                          readOnly: state.submitting,
                          keyboardType: TextInputType.multiline,
                          textInputAction: TextInputAction.newline,
                          maxLines: compact ? 2 : 4,
                          minLines: 1,
                          decoration: InputDecoration(
                            hintText: strings.draftHint,
                            hintStyle: TextStyle(
                              color: colors.onSurfaceVariant,
                            ),
                            filled: false,
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            contentPadding: const EdgeInsets.symmetric(
                              vertical: 12,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ValueListenableBuilder(
                      valueListenable: _draft,
                      builder: (context, value, _) => IconButton.filled(
                        tooltip: strings.sendEntry,
                        style: IconButton.styleFrom(
                          backgroundColor: colors.primary,
                          foregroundColor: colors.onPrimary,
                          disabledBackgroundColor:
                              colors.surfaceContainerHighest,
                          disabledForegroundColor: colors.onSurfaceVariant,
                        ),
                        onPressed: state.submitting || value.text.trim().isEmpty
                            ? null
                            : _submit,
                        icon: state.submitting
                            ? const SizedBox.square(
                                dimension: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.arrow_upward_rounded),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
