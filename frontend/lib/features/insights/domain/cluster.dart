final class Cluster {
  Cluster({
    required this.id,
    required this.userId,
    required this.title,
    required this.description,
    required Iterable<double> centroid,
    required this.importance,
    required this.createdAt,
    required this.updatedAt,
  }) : centroid = List.unmodifiable(centroid);

  final String id;
  final String userId;
  final String title;
  final String description;
  final List<double> centroid;
  final double importance;
  final DateTime createdAt;
  final DateTime updatedAt;
}

final class ClusterMembership {
  const ClusterMembership({
    required this.clusterId,
    required this.thoughtId,
    required this.entryId,
    required this.title,
    required this.content,
    required this.type,
    required this.relevance,
    required this.createdAt,
  });

  final String clusterId;
  final String thoughtId;
  final String entryId;
  final String title;
  final String content;
  final String type;
  final double relevance;
  final DateTime createdAt;
}
