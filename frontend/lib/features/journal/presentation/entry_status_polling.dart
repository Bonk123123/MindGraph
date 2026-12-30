import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/di/journal_providers.dart';

/// Observe processing while the map or the entry list is visible.
class EntryStatusPolling extends ConsumerStatefulWidget {
  const EntryStatusPolling({
    required this.active,
    required this.child,
    super.key,
  });

  final bool active;
  final Widget child;

  @override
  ConsumerState<EntryStatusPolling> createState() => _EntryStatusPollingState();
}

class _EntryStatusPollingState extends ConsumerState<EntryStatusPolling>
    with WidgetsBindingObserver {
  Timer? _timer;
  bool _foreground = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _foreground = _visible(WidgetsBinding.instance.lifecycleState);
  }

  bool _visible(AppLifecycleState? state) =>
      state == null ||
      state == AppLifecycleState.resumed ||
      state == AppLifecycleState.inactive;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = _visible(state);
    if (foreground != _foreground) {
      setState(() => _foreground = foreground);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final route = ModalRoute.of(context);
    final shouldPoll =
        _foreground &&
        widget.active &&
        (route?.isCurrent ?? true) &&
        ref.watch(
          entryListControllerProvider.select(
            (state) =>
                !state.loading &&
                state.entries.any((e) => e.status.isProcessing),
          ),
        );
    if (shouldPoll) {
      _timer ??= Timer.periodic(const Duration(seconds: 2), (timer) {
        bool current() =>
            mounted &&
            timer.isActive &&
            _foreground &&
            widget.active &&
            (route?.isCurrent ?? true);
        if (current()) {
          unawaited(
            ref
                .read(entryListControllerProvider.notifier)
                .refreshProcessing(isCurrent: current),
          );
        }
      });
    } else {
      _timer?.cancel();
      _timer = null;
    }
    return widget.child;
  }
}
