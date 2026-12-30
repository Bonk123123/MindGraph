import '../domain/graph.dart';
import '../domain/graph_repository.dart';
import '../domain/relation.dart';

enum GraphFailure implements Exception { unavailable, missing, invalid, conflict }

final class ManageGraph {
  const ManageGraph(this._repository);

  final GraphRepository _repository;

  Future<GraphSnapshot> load() => _repository.load();

  Future<GraphSnapshot> savePositions(Iterable<PositionChange> changes) async {
    try {
      return await _repository.savePositions(PositionBatch(changes));
    } on ArgumentError {
      throw GraphFailure.invalid;
    }
  }

  Future<List<Relation>> listRelations(String thoughtId) =>
      _repository.listRelations(thoughtId);

  Future<Relation> getRelation(String id) => _repository.getRelation(id);

  Future<Relation> createRelation(
    SemanticGraph graph,
    String sourceId,
    String targetId,
    double similarity,
  ) async {
    final source = graph.nodes[sourceId];
    final target = graph.nodes[targetId];
    if (source == null || target == null) throw GraphFailure.invalid;
    try {
      return await _repository.createRelation(
        ThoughtPair(source, target),
        Similarity(similarity),
      );
    } on ArgumentError {
      throw GraphFailure.invalid;
    }
  }

  Future<Relation> updateRelation(String id, double similarity) async {
    try {
      return await _repository.updateRelation(id, Similarity(similarity));
    } on ArgumentError {
      throw GraphFailure.invalid;
    }
  }

  Future<void> deleteRelation(String id) => _repository.deleteRelation(id);
}
