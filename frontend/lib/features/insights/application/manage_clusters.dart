import '../domain/cluster.dart';
import '../domain/cluster_changes.dart';
import '../domain/cluster_repository.dart';

final class ManageClusters {
  const ManageClusters(this._repository);

  final ClusterRepository _repository;

  Future<List<Cluster>> list() => _repository.list();

  Future<Cluster> get(String id) => _repository.get(id);

  Future<List<ClusterMembership>> listMembers(String id) =>
      _repository.listMembers(id);

  Future<Cluster> update(String id, ClusterChanges changes) =>
      _repository.update(id, changes);

  Future<void> delete(String id) => _repository.delete(id);

  Future<void> removeMember(String id, String thoughtId) =>
      _repository.removeMember(id, thoughtId);
}
