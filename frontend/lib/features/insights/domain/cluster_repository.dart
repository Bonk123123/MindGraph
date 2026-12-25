import 'cluster.dart';
import 'cluster_changes.dart';

abstract interface class ClusterRepository {
  Future<List<Cluster>> list();
  Future<Cluster> get(String id);
  Future<List<ClusterMembership>> listMembers(String id);
  Future<Cluster> update(String id, ClusterChanges changes);
  Future<void> delete(String id);
  Future<void> removeMember(String id, String thoughtId);
}
