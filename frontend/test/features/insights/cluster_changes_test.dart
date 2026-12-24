import 'package:flutter_test/flutter_test.dart';
import 'package:mindgraph/features/insights/domain/cluster.dart';
import 'package:mindgraph/features/insights/domain/cluster_changes.dart';

void main() {
  final cluster = Cluster(
    id: 'cluster',
    userId: 'owner',
    title: 'Weekend plans',
    description: 'Ideas for Saturday',
    centroid: [0.5],
    importance: 0.5,
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026),
  );

  test('an edit omits unchanged fields and requires at least one change', () {
    ClusterChanges edit(String description) => ClusterChanges.fromEdit(
      cluster,
      title: cluster.title,
      description: description,
      importance: cluster.importance,
    );

    expect(() => edit(cluster.description), throwsA(ClusterChangeError.empty));
    final changes = edit(' Ideas for Sunday ');
    expect(changes.title, isNull);
    expect(changes.description, 'Ideas for Sunday');
    expect(changes.importance, isNull);
  });

  test('clearing the description rejects the entire edit', () {
    expect(
      () => ClusterChanges.fromEdit(
        cluster,
        title: 'Sunday plans',
        description: '\u0085\u3000',
        importance: 0,
      ),
      throwsA(ClusterChangeError.description),
    );
  });

  test('whitespace around stored text does not create a change', () {
    ClusterChanges edit(double importance) => ClusterChanges.fromEdit(
      cluster,
      title: ' ${cluster.title} ',
      description: '\u0085${cluster.description}\u3000',
      importance: importance,
    );

    expect(() => edit(cluster.importance), throwsA(ClusterChangeError.empty));

    final changes = edit(0.75);
    expect(changes.title, isNull);
    expect(changes.description, isNull);
    expect(changes.importance, 0.75);
  });

  test('trims supplied fields and counts Unicode code points', () {
    final title = '🌱' * ClusterChanges.maxTitleLength;
    final description = 'я' * ClusterChanges.maxDescriptionLength;
    final changes = ClusterChanges(
      title: '  $title\n',
      description: '\t$description ',
      importance: 1,
    );
    expect(changes.title, title);
    expect(changes.description, description);
    expect(changes.importance, 1);
    expect(ClusterChanges(importance: 0).title, isNull);
    expect(ClusterChanges(title: '\u0085\ufeff\u0085').title, '\ufeff');
  });

  test('rejects empty patches, invalid text, and out-of-range importance', () {
    expect(() => ClusterChanges(), throwsA(ClusterChangeError.empty));
    for (final title in [' ', 'a\u0000b', '🌱' * 201]) {
      expect(
        () => ClusterChanges(title: title),
        throwsA(ClusterChangeError.title),
      );
    }
    for (final description in ['\n', 'x\u0000y', 'я' * 2001]) {
      expect(
        () => ClusterChanges(description: description),
        throwsA(ClusterChangeError.description),
      );
    }
    for (final value in [-0.01, 1.01, double.nan, double.infinity]) {
      expect(
        () => ClusterChanges(importance: value),
        throwsA(ClusterChangeError.importance),
      );
    }
  });
}
