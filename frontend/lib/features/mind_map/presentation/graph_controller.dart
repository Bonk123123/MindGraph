import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../application/manage_graph.dart';
import '../domain/graph.dart';

typedef GraphState = ({
  AsyncValue<GraphSnapshot> snapshot,
  String? selectedId,
  bool busy,
  GraphFailure? failure,
});

final class GraphController extends StateNotifier<GraphState> {
  GraphController(this._graph)
    : super((
        snapshot: const AsyncLoading(),
        selectedId: null,
        busy: false,
        failure: null,
      )) {
    unawaited(refresh());
  }

  final ManageGraph _graph;
  bool _refreshPending = false;

  /// A confirmed server change can arrive while a pin or relation is saving.
  /// Reconcile once after the active operation instead of discarding its result.
  void requestRefresh() {
    if (!mounted) return;
    if (state.busy) {
      _refreshPending = true;
    } else {
      unawaited(refresh());
    }
  }

  void select(String? id) {
    if (!mounted || state.busy) return;
    if (id != null &&
        state.snapshot.valueOrNull?.graph.nodes.containsKey(id) != true) {
      return;
    }
    state = (
      snapshot: state.snapshot,
      selectedId: id,
      busy: false,
      failure: null,
    );
  }

  Future<void> refresh() async {
    if (!mounted || state.busy) return;
    _start();
    _finish(await AsyncValue.guard(_graph.load));
  }

  Future<void> pin(String id, double x, double y) =>
      _save(() => PositionChange.pin(id, x, y));

  Future<void> unpin(String id) => _save(() => PositionChange.unpin(id));

  Future<void> _save(PositionChange Function() change) async {
    if (!_canWrite) return;
    _start();
    try {
      final snapshot = await _graph.savePositions([change()]);
      _finish(AsyncData(snapshot));
    } on ArgumentError {
      if (mounted) _finish(state.snapshot, GraphFailure.invalid);
    } on GraphFailure catch (failure) {
      if (!mounted) return;
      // A lost response can mean the server already applied the change.
      if (failure == GraphFailure.unavailable ||
          failure == GraphFailure.missing) {
        _finish(await AsyncValue.guard(_graph.load), failure);
      } else {
        _finish(state.snapshot, failure);
      }
    }
  }

  Future<void> createRelation(
    String source,
    String target,
    double similarity,
  ) => _mutateRelation(
    () => _graph.createRelation(
      state.snapshot.requireValue.graph,
      source,
      target,
      similarity,
    ),
  );

  Future<void> updateRelation(String id, double similarity) =>
      _mutateRelation(() => _graph.updateRelation(id, similarity));

  Future<void> deleteRelation(String id) =>
      _mutateRelation(() => _graph.deleteRelation(id));

  Future<void> _mutateRelation(Future<void> Function() write) async {
    if (!_canWrite) return;
    _start();
    try {
      await write();
    } on GraphFailure catch (failure) {
      if (mounted) _finish(state.snapshot, failure);
      return;
    }
    if (mounted) _finish(await AsyncValue.guard(_graph.load));
  }

  bool get _canWrite => mounted && !state.busy && state.snapshot.hasValue;

  void _start() {
    state = (
      snapshot: state.snapshot,
      selectedId: state.selectedId,
      busy: true,
      failure: null,
    );
  }

  void _finish(AsyncValue<GraphSnapshot> snapshot, [GraphFailure? failure]) {
    if (!mounted) return;
    final id = state.selectedId;
    state = (
      snapshot: snapshot,
      selectedId: snapshot.valueOrNull?.graph.nodes.containsKey(id) == true
          ? id
          : null,
      busy: false,
      failure: failure,
    );
    if (_refreshPending) {
      _refreshPending = false;
      unawaited(refresh());
    }
  }
}
