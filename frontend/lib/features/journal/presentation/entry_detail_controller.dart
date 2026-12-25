import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../application/journal_entries.dart';
import '../application/journal_failure.dart';
import '../domain/entry.dart';

typedef EntryDetailState = ({Entry? entry, bool busy, Object? failure});

final class EntryDetailController extends StateNotifier<EntryDetailState> {
  EntryDetailController(
    this._entries,
    this.id, {
    this.pollInterval = const Duration(seconds: 2),
    bool Function()? isRouteCurrent,
  }) : _isRouteCurrent = isRouteCurrent,
       super((entry: null, busy: false, failure: null));

  final JournalEntries _entries;
  final String id;
  final Duration pollInterval;
  final bool Function()? _isRouteCurrent;
  Timer? _timer;
  int _generation = 0;
  bool _reading = false;
  bool _paused = false;
  bool _left = false;
  bool _reloadAfterConflict = false;

  Future<void> refresh() async {
    await _read();
  }

  Future<bool> _read() async {
    if (!_active || !_canRead || state.busy || _reading) return false;
    _timer?.cancel();
    _reading = true;
    final generation = ++_generation;
    try {
      final entry = await _entries.get(id);
      if (!_isCurrent(generation) || !_canRead) return false;
      _reloadAfterConflict = false;
      if (entry.version >= (state.entry?.version ?? 0)) {
        state = (entry: entry, busy: false, failure: null);
      }
      return true;
    } on JournalFailure catch (failure) {
      if (!_isCurrent(generation) || !_canRead) return false;
      _reloadAfterConflict = false;
      state = (
        entry: failure == JournalFailure.notFound ? null : state.entry,
        busy: false,
        failure: failure,
      );
      return false;
    } finally {
      if (_isCurrent(generation)) {
        _reading = false;
        _schedulePoll();
      }
    }
  }

  void pausePolling() {
    if (_paused) return;
    _paused = true;
    _supersedeRead();
  }

  void resumePolling() {
    if (!_active || (!_paused && !_reloadAfterConflict)) return;
    _paused = false;
    if (!_canRead || _timer?.isActive == true) return;
    if (state.entry == null && state.failure == null && !state.busy) {
      // The detail activates polling during build.
      _timer = Timer(Duration.zero, () => unawaited(refresh()));
    } else {
      _schedulePoll();
    }
  }

  void leave() {
    _left = true;
    _supersedeRead();
  }

  Future<bool> update(String draft) =>
      _write((_) => _entries.update(id, draft));

  Future<bool> delete() => _write((_) async {
    await _entries.delete(id);
    return null;
  });

  Future<bool> retry() {
    if (!_active ||
        !_canRead ||
        _reloadAfterConflict ||
        state.entry?.status != EntryStatus.failed) {
      return Future.value(false);
    }
    return _write(
      (entry) async {
        await _entries.retry(id);
        return entry.withStatus(EntryStatus.pending);
      },
      reloadOnConflict: true,
    );
  }

  Future<bool> _write(
    Future<Entry?> Function(Entry) operation, {
    bool reloadOnConflict = false,
  }) async {
    if (!_active || state.busy) return false;
    final entry = state.entry;
    if (entry == null) return false;
    _supersedeRead();
    _reloadAfterConflict = false;
    state = (entry: entry, busy: true, failure: null);
    try {
      final result = await operation(entry);
      if (!_active) return false;
      state = (entry: result, busy: false, failure: null);
      return true;
    } on InvalidEntryContent catch (failure) {
      _writeFailed(entry, failure);
      return false;
    } on JournalFailure catch (failure) {
      if (_active && reloadOnConflict && failure == JournalFailure.conflict) {
        _reloadAfterConflict = true;
        state = (entry: entry, busy: false, failure: null);
        return await _read();
      }
      _writeFailed(entry, failure);
      return false;
    } finally {
      _schedulePoll();
    }
  }

  void _writeFailed(Entry entry, Object failure) {
    if (!_active) return;
    state = (
      entry: failure == JournalFailure.notFound ? null : entry,
      busy: false,
      failure: failure,
    );
  }

  bool get _active => mounted && !_left;

  // Navigation can change before the detail widget rebuilds.
  bool get _canRead => !_paused && (_isRouteCurrent?.call() ?? true);

  bool _isCurrent(int generation) => _active && generation == _generation;

  void _supersedeRead() {
    _generation++;
    _reading = false;
    _timer?.cancel();
  }

  void _schedulePoll() {
    _timer?.cancel();
    if (!_active || !_canRead || _reading || state.busy) return;
    if (_reloadAfterConflict) {
      _timer = Timer(Duration.zero, () => unawaited(refresh()));
      return;
    }
    if (state.entry?.status.isProcessing != true) return;
    if (state.failure == JournalFailure.unauthorized ||
        state.failure == JournalFailure.cancelled) {
      return;
    }
    _timer = Timer(pollInterval, () => unawaited(refresh()));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
