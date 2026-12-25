import '../domain/cluster.dart';
import '../domain/cluster_changes.dart';
import '../domain/thought_detail.dart';

final class ClusterDto {
  ClusterDto(Object? json) : _json = json as Map<String, Object?>;

  final Map<String, Object?> _json;

  Cluster toDomain() => Cluster(
    id: _json['id'] as String,
    userId: _json['user_id'] as String,
    title: _json['title'] as String,
    description: _json['description'] as String,
    centroid: (_json['centroid'] as List<Object?>).map(_number),
    importance: _number(_json['importance']),
    createdAt: DateTime.parse(_json['created_at'] as String),
    updatedAt: DateTime.parse(_json['updated_at'] as String),
  );
}

final class ClusterMembershipDto {
  ClusterMembershipDto(Object? json) : _json = json as Map<String, Object?>;

  final Map<String, Object?> _json;

  ClusterMembership toDomain() => ClusterMembership(
    clusterId: _json['cluster_id'] as String,
    thoughtId: _json['thought_id'] as String,
    entryId: _json['entry_id'] as String,
    title: _json['title'] as String,
    content: _json['content'] as String,
    type: _json['type'] as String,
    relevance: _number(_json['relevance']),
    createdAt: DateTime.parse(_json['created_at'] as String),
  );
}

final class ThoughtDetailDto {
  ThoughtDetailDto(Object? json) : _json = json as Map<String, Object?>;

  final Map<String, Object?> _json;

  ThoughtDetail toDomain() => ThoughtDetail(
    id: _json['id'] as String,
    title: _json['title'] as String,
    content: _json['content'] as String,
  );
}

Map<String, Object?> clusterPatchBody(ClusterChanges changes) => {
  if (changes.title case final title?) 'title': title,
  if (changes.description case final description?) 'description': description,
  if (changes.importance case final importance?) 'importance': importance,
};

double _number(Object? raw) {
  final value = (raw as num).toDouble();
  if (!value.isFinite) throw const FormatException('Non-finite cluster number');
  return value;
}
