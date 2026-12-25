import 'cluster.dart';

enum ClusterChangeError implements Exception {
  empty,
  title,
  description,
  importance,
}

final class ClusterChanges {
  factory ClusterChanges({
    String? title,
    String? description,
    double? importance,
  }) {
    if (title == null && description == null && importance == null) {
      throw ClusterChangeError.empty;
    }
    if (importance != null && !(importance >= 0 && importance <= 1)) {
      throw ClusterChangeError.importance;
    }
    return ClusterChanges._(
      title: title == null
          ? null
          : _normalize(title, maxTitleLength, ClusterChangeError.title),
      description: description == null
          ? null
          : _normalize(
              description,
              maxDescriptionLength,
              ClusterChangeError.description,
            ),
      importance: importance,
    );
  }

  factory ClusterChanges.fromEdit(
    Cluster cluster, {
    required String title,
    required String description,
    required double importance,
  }) => ClusterChanges(
    title: _editedText(title, cluster.title),
    description: _editedText(description, cluster.description),
    importance: importance == cluster.importance ? null : importance,
  );

  const ClusterChanges._({this.title, this.description, this.importance});

  static const maxTitleLength = 200;
  static const maxDescriptionLength = 2000;

  // Match Unicode White_Space as used by the backend's strings.TrimSpace.
  static final _edgeWhitespace = RegExp(
    r'^[\u0009-\u000d\u0020\u0085\u00a0\u1680\u2000-\u200a\u2028\u2029\u202f\u205f\u3000]+'
    r'|[\u0009-\u000d\u0020\u0085\u00a0\u1680\u2000-\u200a\u2028\u2029\u202f\u205f\u3000]+$',
    unicode: true,
  );

  final String? title;
  final String? description;
  final double? importance;

  static String? _editedText(String value, String stored) {
    if (value == stored) return null;
    final trimmed = _trim(value);
    return trimmed == stored ? null : trimmed;
  }

  static String _trim(String value) => value.replaceAll(_edgeWhitespace, '');

  static String _normalize(
    String value,
    int maxLength,
    ClusterChangeError error,
  ) {
    final trimmed = _trim(value);
    if (trimmed.isEmpty ||
        trimmed.runes.length > maxLength ||
        trimmed.contains('\u0000')) {
      throw error;
    }
    return trimmed;
  }
}
