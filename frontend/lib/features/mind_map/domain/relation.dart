import 'graph.dart';

final class Similarity {
  Similarity(this.value) {
    if (!isValid(value)) throw ArgumentError('Invalid similarity');
  }

  final double value;

  static bool isValid(double? value) =>
      value != null && value.isFinite && value >= -1 && value <= 1;
}

final class ThoughtPair {
  ThoughtPair(GraphNode source, GraphNode target)
    : sourceId = source.id,
      targetId = target.id {
    if (source.type != NodeType.thought ||
        target.type != NodeType.thought ||
        sourceId.trim().isEmpty ||
        targetId.trim().isEmpty ||
        sourceId.toLowerCase() == targetId.toLowerCase()) {
      throw ArgumentError('Expected two distinct thoughts');
    }
  }

  final String sourceId;
  final String targetId;
}

final class Relation {
  const Relation({
    required this.id,
    required this.sourceId,
    required this.targetId,
    required this.similarity,
    required this.userId,
    required this.createdAt,
  });

  final String id;
  final String sourceId;
  final String targetId;
  final Similarity similarity;
  final String userId;
  final DateTime createdAt;

  String otherThought(String id) {
    if (id == sourceId) return targetId;
    if (id == targetId) return sourceId;
    throw ArgumentError('Thought is outside this relation');
  }
}
