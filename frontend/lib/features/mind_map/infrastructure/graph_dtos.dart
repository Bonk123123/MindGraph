import '../domain/graph.dart';
import '../domain/relation.dart';

typedef _Json = Map<String, Object?>;

double _number(Object? raw) {
  final value = (raw as num).toDouble();
  if (!value.isFinite) throw const FormatException('Non-finite graph number');
  return value;
}

final class GraphDto {
  GraphDto(Object? json) : _json = json as _Json;

  final _Json _json;

  GraphSnapshot toDomain() {
    if (!_json.containsKey('nodes') || !_json.containsKey('edges')) {
      throw const FormatException('Incomplete graph');
    }
    final nodes = <GraphNode>[];
    final placements = <String, NodePlacement>{};
    for (final item in _json['nodes'] as List<Object?>? ?? const []) {
      final node = item as _Json;
      final id = node['id'] as String;
      if (id.isEmpty || placements.containsKey(id)) {
        throw const FormatException('Invalid graph node ID');
      }
      final position = node['position'] as _Json;
      placements[id] = (
        x: _number(position['x']),
        y: _number(position['y']),
        pinned: node['pinned'] as bool,
      );
      nodes.add(
        GraphNode(
          id: id,
          type: NodeType.values.byName(node['type'] as String),
          title: node['title'] as String,
          content: node['content'] as String,
          importance: _number(node['importance']),
          clusterIds: (node['cluster_ids'] as List<Object?>? ?? const [])
              .cast<String>(),
        ),
      );
    }
    final edges = <GraphEdge>[];
    for (final item in _json['edges'] as List<Object?>? ?? const []) {
      final edge = item as _Json;
      edges.add(
        GraphEdge(
          id: edge['id'] as String,
          sourceId: edge['source_id'] as String,
          targetId: edge['target_id'] as String,
          type: EdgeType.values.byName(edge['type'] as String),
          weight: _number(edge['weight']),
        ),
      );
    }
    return GraphSnapshot(SemanticGraph(nodes, edges), placements);
  }
}

final class RelationDto {
  RelationDto(Object? json) : _json = json as _Json;

  final _Json _json;

  Relation toDomain() => Relation(
    id: _json['id'] as String,
    sourceId: _json['source_id'] as String,
    targetId: _json['target_id'] as String,
    similarity: Similarity(_number(_json['similarity'])),
    userId: _json['user_id'] as String,
    createdAt: DateTime.parse(_json['created_at'] as String),
  );
}

Map<String, Object?> positionsBody(PositionBatch batch) => {
  'positions': [
    for (final change in batch.changes)
      {
        'id': change.id,
        'pinned': change.point != null,
        if (change.point case final point?) ...{'x': point.x, 'y': point.y},
      },
  ],
};

Map<String, Object?> relationBody(ThoughtPair pair, Similarity similarity) => {
  'source_id': pair.sourceId,
  'target_id': pair.targetId,
  'similarity': similarity.value,
};
