import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/cognition/domain/thought.dart';
import '../../features/journal/application/journal_failure.dart';
import '../di/cognition_providers.dart';
import '../di/journal_providers.dart';
import 'refresh.dart';

class ThoughtsWorkflow extends ConsumerStatefulWidget {
  const ThoughtsWorkflow({required this.entryId, super.key});

  final String entryId;

  @override
  ConsumerState<ThoughtsWorkflow> createState() => _ThoughtsWorkflowState();
}

class _ThoughtsWorkflowState extends ConsumerState<ThoughtsWorkflow> {
  ModalRoute<dynamic>? _route;
  Timer? _retryPoll;
  Timer? _reload;
  bool _awaitingCompletion = false;
  // A write retains the source status even if the poll has already finished.
  late final _processingStatus = entryThoughtsControllerProvider(
    widget.entryId,
  ).select((state) => state.asData?.value.source.processingStatus);
  late final EntryDetailRoute _polling = (
    id: widget.entryId,
    isCurrent: () => mounted && _route?.isCurrent == true,
  );

  @override
  void initState() {
    super.initState();
    ref.listenManual(_processingStatus, (_, status) {
      if (status == null) return;
      // A manual read can observe completion while the poll is detached
      // during AsyncLoading. Keep the last processing state across retries.
      if (_awaitingCompletion && status == EntryProcessingStatus.processed) {
        ref.read(refreshInsightsProvider)();
      }
      _awaitingCompletion = _isProcessing(status);
    }, fireImmediately: true);
  }

  bool _isProcessing(EntryProcessingStatus? status) =>
      status == EntryProcessingStatus.pending ||
      status == EntryProcessingStatus.processing;

  @override
  void dispose() {
    _retryPoll?.cancel();
    _reload?.cancel();
    super.dispose();
  }

  void _reloadThoughts() {
    if (!mounted || _route?.isCurrent != true) return;
    final thoughts = entryThoughtsControllerProvider(widget.entryId);
    if (!_isProcessing(ref.read(_processingStatus))) return;
    // A concurrent write can temporarily suppress refresh. Retry only if the
    // controller still has its old data instead of starting a fresh read.
    ref.read(thoughts.notifier).refresh();
    if (ref.read(thoughts).asData != null) {
      _reload = Timer(const Duration(seconds: 2), _reloadThoughts);
    }
  }

  @override
  Widget build(BuildContext context) {
    _route = ModalRoute.of(context);
    if (_isProcessing(ref.watch(_processingStatus))) {
      final detail = entryDetailControllerProvider(_polling);
      final controller = ref.watch(detail.notifier);

      // The journal controller polls once it has a processing entry. Until
      // then, the thoughts source is our evidence that processing is active.
      void retryInitialPoll() {
        if (_route?.isCurrent != true || _retryPoll?.isActive == true) return;
        _retryPoll = Timer(controller.pollInterval, () {
          if (!mounted || _route?.isCurrent != true) return;
          if (!_isProcessing(ref.read(_processingStatus))) return;
          unawaited(controller.refresh());
        });
      }

      ref.listen(detail, (_, next) {
        final entry = next.entry;
        if (entry == null && next.failure == JournalFailure.unavailable) {
          retryInitialPoll();
          return;
        }
        _retryPoll?.cancel();
        if (entry?.status.isProcessing != false &&
            next.failure != JournalFailure.notFound) {
          return;
        }
        // The poll already reported completion, even if a write delays reload.
        _awaitingCompletion = false;
        ref.read(refreshInsightsProvider)();
        _reloadThoughts();
      });
      if (_route?.isCurrent == true) {
        final current = ref.read(detail);
        if (current.entry?.status.isProcessing == false ||
            current.failure == JournalFailure.notFound) {
          if (_reload?.isActive != true) {
            _reload = Timer(Duration.zero, _reloadThoughts);
          }
        } else {
          controller.resumePolling();
          if (current.entry == null &&
              current.failure == JournalFailure.unavailable) {
            retryInitialPoll();
          }
        }
      } else {
        _retryPoll?.cancel();
        _reload?.cancel();
        controller.pausePolling();
      }
    } else {
      _retryPoll?.cancel();
      _reload?.cancel();
    }
    return EntryThoughtsPage(
      entryId: widget.entryId,
      openSearch: () => context.pushNamed('thoughtSearch'),
    );
  }
}
