enum NodeType { thought, cluster }

enum EdgeType { relation, membership }

final class GraphNode {
  GraphNode({
    required this.id,
    required this.type,
    required this.title,
    required this.content,
    required this.importance,
    required Iterable<String> clusterIds,
  }) : clusterIds = List.unmodifiable(clusterIds);

  final String id;
  final NodeType type;
  final String title;
  final String content;
  final double importance;
  final List<String> clusterIds;
}

final class GraphEdge {
  const GraphEdge({
    required this.id,
    required this.sourceId,
    required this.targetId,
    required this.type,
    required this.weight,
  });

  final String id;
  final String sourceId;
  final String targetId;
  final EdgeType type;
  final double weight;
}

final class SemanticGraph {
  SemanticGraph(Iterable<GraphNode> nodes, Iterable<GraphEdge> edges)
    : nodes = Map.unmodifiable({for (final node in nodes) node.id: node}),
      edges = List.unmodifiable(edges);

  final Map<String, GraphNode> nodes;
  final List<GraphEdge> edges;
}

/// A persisted layout value in server units, independent of the viewport.
typedef NodePlacement = ({double x, double y, bool pinned});

final class GraphSnapshot {
  GraphSnapshot(this.graph, Map<String, NodePlacement> placements)
    : placements = Map.unmodifiable(placements);

  final SemanticGraph graph;
  final Map<String, NodePlacement> placements;
}

final class PositionChange {
  PositionChange.pin(this.id, double x, double y) : point = (x: x, y: y) {
    if (!x.isFinite || !y.isFinite) throw ArgumentError('Invalid position');
    _validateId();
  }

  PositionChange.unpin(this.id) : point = null {
    _validateId();
  }

  final String id;
  final ({double x, double y})? point;

  void _validateId() {
    if (id.trim().isEmpty) throw ArgumentError('Missing node ID');
  }
}

final class PositionBatch {
  PositionBatch(Iterable<PositionChange> changes)
    : changes = List.unmodifiable(changes) {
    final ids = this.changes.map((change) => change.id.toLowerCase()).toSet();
    if (ids.isEmpty || ids.length > 1000 || ids.length != this.changes.length) {
      throw ArgumentError('Expected 1–1000 unique node IDs');
    }
  }

  final List<PositionChange> changes;
}
