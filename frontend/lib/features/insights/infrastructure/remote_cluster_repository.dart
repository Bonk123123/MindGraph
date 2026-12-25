import '../../../core/errors/failure.dart';
import '../application/cluster_failure.dart';
import '../domain/cluster.dart';
import '../domain/cluster_changes.dart';
import '../domain/cluster_repository.dart';
import '../domain/thought_detail.dart';
import 'cluster_data_source.dart';
import 'cluster_dtos.dart';

final class RemoteClusterRepository
    implements ClusterRepository, ThoughtDetailRepository {
  const RemoteClusterRepository(this._source);

  final ClusterDataSource _source;

  @override
  Future<List<Cluster>> list() => _translate(() async {
    final json = await _source.list() as List<Object?>;
    return List.unmodifiable(json.map((item) => ClusterDto(item).toDomain()));
  });

  @override
  Future<Cluster> get(String id) =>
      _translate(() async => ClusterDto(await _source.get(id)).toDomain());

  @override
  Future<ThoughtDetail> getThought(String id) => _translate(
    () async => ThoughtDetailDto(await _source.getThought(id)).toDomain(),
  );

  @override
  Future<List<ClusterMembership>> listMembers(String id) =>
      _translate(() async {
        final json = await _source.listMembers(id) as List<Object?>;
        return List.unmodifiable(
          json.map((item) => ClusterMembershipDto(item).toDomain()),
        );
      });

  @override
  Future<Cluster> update(String id, ClusterChanges changes) => _translate(
    () async =>
        ClusterDto(await _source.update(id, clusterPatchBody(changes)))
            .toDomain(),
  );

  @override
  Future<void> delete(String id) => _translate(() => _source.delete(id));

  @override
  Future<void> removeMember(String id, String thoughtId) =>
      _translate(() => _source.removeMember(id, thoughtId));

  Future<T> _translate<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on Failure catch (failure) {
      throw switch (failure) {
        Failure.notFound => ClusterFailure.missing,
        Failure.invalidRequest || Failure.conflict => ClusterFailure.rejected,
        _ => ClusterFailure.unavailable,
      };
    } on FormatException {
      throw ClusterFailure.unavailable;
    } on TypeError {
      throw ClusterFailure.unavailable;
    }
  }
}
