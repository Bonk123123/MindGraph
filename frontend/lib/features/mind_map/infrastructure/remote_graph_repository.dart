import '../../../core/errors/failure.dart';
import '../application/manage_graph.dart';
import '../domain/graph.dart';
import '../domain/graph_repository.dart';
import '../domain/relation.dart';
import 'graph_data_source.dart';
import 'graph_dtos.dart';

final class RemoteGraphRepository implements GraphRepository {
  const RemoteGraphRepository(this._source);

  final GraphDataSource _source;

  @override
  Future<GraphSnapshot> load() =>
      _translate(() async => GraphDto(await _source.load()).toDomain());

  @override
  Future<GraphSnapshot> savePositions(PositionBatch batch) => _translate(
    () async => GraphDto(await _source.savePositions(positionsBody(batch)))
        .toDomain(),
  );

  @override
  Future<List<Relation>> listRelations(String thoughtId) => _translate(() async {
    final items = await _source.listRelations(thoughtId) as List<Object?>;
    final relations = items.map((item) => RelationDto(item).toDomain());
    if (relations.any(
      (r) => r.sourceId != thoughtId && r.targetId != thoughtId,
    )) {
      throw const FormatException('Unexpected relation endpoint');
    }
    return List.unmodifiable(relations);
  });

  @override
  Future<Relation> getRelation(String id) =>
      _translate(() async => RelationDto(await _source.getRelation(id)).toDomain());

  @override
  Future<Relation> createRelation(ThoughtPair pair, Similarity similarity) =>
      _translate(() async => RelationDto(
        await _source.createRelation(relationBody(pair, similarity)),
      ).toDomain());

  @override
  Future<Relation> updateRelation(String id, Similarity similarity) =>
      _translate(() async => RelationDto(
        await _source.updateRelation(id, {'similarity': similarity.value}),
      ).toDomain());

  @override
  Future<void> deleteRelation(String id) =>
      _translate(() => _source.deleteRelation(id));

  Future<T> _translate<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on Failure catch (failure) {
      throw switch (failure) {
        Failure.invalidRequest => GraphFailure.invalid,
        Failure.notFound => GraphFailure.missing,
        Failure.conflict => GraphFailure.conflict,
        _ => GraphFailure.unavailable,
      };
    } on FormatException {
      throw GraphFailure.unavailable;
    } on TypeError {
      throw GraphFailure.unavailable;
    } on ArgumentError {
      throw GraphFailure.unavailable;
    }
  }
}
