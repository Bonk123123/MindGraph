import 'graph.dart';
import 'relation.dart';

abstract interface class GraphRepository {
  Future<GraphSnapshot> load();
  Future<GraphSnapshot> savePositions(PositionBatch batch);
  Future<List<Relation>> listRelations(String thoughtId);
  Future<Relation> getRelation(String id);
  Future<Relation> createRelation(ThoughtPair pair, Similarity similarity);
  Future<Relation> updateRelation(String id, Similarity similarity);
  Future<void> deleteRelation(String id);
}
