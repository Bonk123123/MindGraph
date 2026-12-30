import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mindgraph/app/app.dart';
import 'package:mindgraph/app/di/app_providers.dart';
import 'package:mindgraph/app/di/identity_providers.dart';
import 'package:mindgraph/app/di/insights_providers.dart';
import 'package:mindgraph/core/errors/failure.dart';
import 'package:mindgraph/core/network/dio_client.dart';
import 'package:mindgraph/features/identity/domain/session_tokens.dart';
import 'package:mindgraph/features/insights/application/cluster_failure.dart';
import 'package:mindgraph/features/insights/application/get_thought_detail.dart';
import 'package:mindgraph/features/insights/domain/cluster.dart';
import 'package:mindgraph/features/insights/domain/cluster_changes.dart';
import 'package:mindgraph/features/insights/domain/cluster_repository.dart';
import 'package:mindgraph/features/insights/infrastructure/cluster_data_source.dart';
import 'package:mindgraph/features/insights/infrastructure/remote_cluster_repository.dart';
import 'package:mindgraph/features/insights/presentation/cluster_pages.dart';
import 'package:mindgraph/l10n/app_localizations.dart';
import 'package:mocktail/mocktail.dart';

import '../identity/fakes.dart';

void main() {
  testWidgets('the app opens clusters and thought detail after sign-in', (
    tester,
  ) async {
    final identity = FakeIdentityRepository()
      ..onSignIn = (_) async => SessionTokens(
        accessToken: 'access',
        refreshToken: 'refresh',
        accessExpiresAt: DateTime.now().add(const Duration(hours: 1)),
      );
    final repository = _Repository();
    final cluster = _cluster();
    final firstMember = ClusterMembership(
      clusterId: cluster.id,
      thoughtId: 'another-thought',
      entryId: 'another-entry',
      title: 'Water the plants',
      content: 'Check the pots on the balcony.',
      type: 'idea',
      relevance: 0.9,
      createdAt: cluster.createdAt,
    );
    final member = ClusterMembership(
      clusterId: cluster.id,
      thoughtId: 'thought',
      entryId: 'entry',
      title: 'Visit the park',
      content: 'Pack lunch and bring a picnic blanket.',
      type: 'idea',
      relevance: 0.8,
      createdAt: cluster.createdAt,
    );
    when(repository.list).thenAnswer((_) async => [cluster]);
    when(() => repository.get(cluster.id)).thenAnswer((_) async => cluster);
    when(
      () => repository.listMembers(cluster.id),
    ).thenAnswer((_) async => [firstMember, member]);
    var thoughtReads = 0;
    final getThought = _thoughtLookup((path) {
      expect(path, '/thoughts/${member.thoughtId}');
      thoughtReads++;
      return _thoughtResponse(member.thoughtId);
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          identityRepositoryProvider.overrideWithValue(identity),
          sessionStoreProvider.overrideWithValue(MemorySessionStore()),
          clusterRepositoryProvider.overrideWith((ref) => repository),
          getThoughtDetailProvider.overrideWith((ref) => getThought),
        ],
        child: const MindGraphApp(),
      ),
    );
    await tester.pumpAndSettle();
    ProviderScope.containerOf(
      tester.element(find.byType(MindGraphApp)),
    ).read(routerProvider).go('/clusters');
    await tester.pumpAndSettle();
    verifyNever(repository.list);

    final signIn = find.widgetWithText(FilledButton, 'Sign in');
    await tester.tap(signIn);
    await tester.pumpAndSettle();
    expect(find.text('Check your email and password.'), findsOneWidget);

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'person@example.test');
    await tester.enterText(fields.at(1), 'password');
    await tester.tap(signIn);
    await tester.pumpAndSettle();

    await tester.tap(find.text(cluster.title));
    await tester.pumpAndSettle();
    await tester.tap(find.text(member.title));
    await tester.pumpAndSettle();

    expect(find.text('Thought'), findsOneWidget);
    expect(find.text('Current thought title'), findsOneWidget);
    expect(find.text(firstMember.title), findsNothing);
    expect(
      tester.widget<SelectableText>(find.byType(SelectableText)).data,
      'Current thought content',
    );
    expect(thoughtReads, 1);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Cluster'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text(cluster.title), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Show menu'));
    await tester.pumpAndSettle();
    expect(find.text('Clusters'), findsOneWidget);
  });

  testWidgets('a thought link survives cluster deletion and can retry', (
    tester,
  ) async {
    final restoring = Completer<SessionTokens?>();
    final repository = _Repository();
    final cluster = _cluster();
    const thoughtId = 'thought';
    when(repository.list).thenAnswer((_) async => []);
    when(() => repository.get(cluster.id)).thenThrow(ClusterFailure.missing);
    var thoughtReads = 0;
    final getThought = _thoughtLookup((path) {
      expect(path, '/thoughts/$thoughtId');
      thoughtReads++;
      if (thoughtReads == 1) throw Failure.serviceUnavailable;
      if (thoughtReads == 2) throw Failure.notFound;
      return _thoughtResponse(thoughtId);
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          identityRepositoryProvider.overrideWithValue(
            FakeIdentityRepository(),
          ),
          sessionStoreProvider.overrideWithValue(
            MemorySessionStore()..onRead = () => restoring.future,
          ),
          clusterRepositoryProvider.overrideWith((ref) => repository),
          getThoughtDetailProvider.overrideWith((ref) => getThought),
        ],
        child: const MindGraphApp(),
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MindGraphApp)),
    );
    container
        .read(routerProvider)
        .go('/clusters/${cluster.id}/thoughts/$thoughtId');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(
      container.read(sessionControllerProvider).status,
      SessionStatus.restoring,
    );
    expect(find.text('Loading\u2026'), findsOneWidget);
    verifyZeroInteractions(repository);
    expect(thoughtReads, 0);

    restoring.complete(
      SessionTokens(
        accessToken: 'access',
        refreshToken: 'refresh',
        accessExpiresAt: DateTime.now().add(const Duration(hours: 1)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Thought unavailable'), findsOneWidget);
    expect(find.byType(SelectableText), findsNothing);

    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('Thought unavailable'), findsNothing);
    expect(find.text('Thought not found'), findsOneWidget);

    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('Thought not found'), findsNothing);
    expect(find.text('Current thought title'), findsOneWidget);
    expect(
      tester.widget<SelectableText>(find.byType(SelectableText)).data,
      'Current thought content',
    );
    expect(thoughtReads, 3);
    verifyNever(() => repository.listMembers(cluster.id));
  });

  testWidgets('cluster list retries an unavailable request', (tester) async {
    final repository = _Repository();
    final initial = Completer<List<Cluster>>();
    when(repository.list).thenAnswer((_) => initial.future);

    await tester.pumpWidget(_app(repository, onOpenThought: (_, _, _) {}));
    expect(find.text('Loading…'), findsOneWidget);

    initial.completeError(ClusterFailure.unavailable);
    await tester.pumpAndSettle();
    expect(find.text('Clusters unavailable'), findsOneWidget);

    final cluster = _cluster();
    when(repository.list).thenAnswer((_) async => [cluster]);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Retry'));
    await tester.pumpAndSettle();
    expect(find.text(cluster.title), findsOneWidget);
    expect(find.text('Clusters unavailable'), findsNothing);
  });

  testWidgets('detail and membership loading can recover to an empty list', (
    tester,
  ) async {
    final repository = _Repository();
    final cluster = _cluster();
    final detail = Completer<Cluster>();
    final members = Completer<List<ClusterMembership>>();
    when(() => repository.get(cluster.id)).thenAnswer((_) => detail.future);
    when(
      () => repository.listMembers(cluster.id),
    ).thenAnswer((_) => members.future);

    await tester.pumpWidget(
      _app(repository, clusterId: cluster.id, onOpenThought: (_, _, _) {}),
    );
    expect(find.text('Loading…'), findsOneWidget);
    expect(find.text(cluster.title), findsNothing);
    verifyNever(() => repository.listMembers(cluster.id));

    detail.complete(cluster);
    await tester.pump();
    await tester.pump();
    expect(find.text(cluster.title), findsOneWidget);
    expect(find.text('Loading…'), findsOneWidget);

    members.completeError(ClusterFailure.unavailable);
    await tester.pumpAndSettle();
    expect(find.text(cluster.title), findsOneWidget);
    expect(find.text('Thoughts unavailable'), findsOneWidget);

    when(() => repository.listMembers(cluster.id)).thenAnswer((_) async => []);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Retry'));
    await tester.pumpAndSettle();
    expect(find.text('No thoughts in this cluster'), findsOneWidget);
    expect(find.text('Thoughts unavailable'), findsNothing);
  });

  testWidgets('empty list uses the active app locale', (tester) async {
    final repository = _Repository();
    when(repository.list).thenAnswer((_) async => []);
    for (final (language, emptyLabel, refreshLabel) in [
      ('en', 'No clusters yet', 'Refresh'),
      ('ru', 'Кластеров пока нет', 'Обновить'),
    ]) {
      await tester.pumpWidget(
        _app(repository, locale: Locale(language), onOpenThought: (_, _, _) {}),
      );
      await tester.pumpAndSettle();
      expect(find.text(emptyLabel), findsOneWidget);
      expect(find.byTooltip(refreshLabel), findsOneWidget);
    }
  });

  testWidgets('retrying unavailable detail can reveal a missing cluster', (
    tester,
  ) async {
    final repository = _Repository();
    final cluster = _cluster();
    when(
      () => repository.get(cluster.id),
    ).thenThrow(ClusterFailure.unavailable);

    await tester.pumpWidget(
      _app(repository, clusterId: cluster.id, onOpenThought: (_, _, _) {}),
    );
    await tester.pumpAndSettle();
    expect(find.text('Clusters unavailable'), findsOneWidget);

    when(() => repository.get(cluster.id)).thenThrow(ClusterFailure.missing);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Retry'));
    await tester.pumpAndSettle();
    expect(find.text('Cluster not found'), findsOneWidget);
    expect(find.text('Clusters unavailable'), findsNothing);
    expect(find.widgetWithText(OutlinedButton, 'Edit cluster'), findsNothing);
    verifyNever(() => repository.listMembers(cluster.id));
  });

  testWidgets('editor validates changes and renders the PATCH response', (
    tester,
  ) async {
    registerFallbackValue(ClusterChanges(importance: 0));
    final repository = _Repository();
    final cluster = _cluster();
    final updated = _cluster(title: 'Server title', importance: 0.75);
    when(() => repository.get(cluster.id)).thenAnswer((_) async => cluster);
    when(() => repository.listMembers(cluster.id)).thenAnswer((_) async => []);
    when(
      () => repository.update(cluster.id, any()),
    ).thenAnswer((_) async => updated);

    await tester.pumpWidget(
      _app(repository, clusterId: cluster.id, onOpenThought: (_, _, _) {}),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(OutlinedButton, 'Edit cluster'));
    await tester.pumpAndSettle();

    final save = find.widgetWithText(FilledButton, 'Save');
    final title = find.widgetWithText(TextField, 'Title');
    final description = find.widgetWithText(TextField, 'Description');
    await tester.enterText(title, ' ${cluster.title} ');
    await tester.enterText(description, ' ${cluster.description} ');
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('Change at least one field.'), findsOneWidget);

    final importance = find.widgetWithText(TextField, 'Importance');
    await tester.enterText(importance, '1.1');
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('Enter a number from 0 to 1.'), findsOneWidget);
    verifyNever(() => repository.update(cluster.id, any()));

    await tester.enterText(importance, '0,75');
    await tester.tap(save);
    await tester.pumpAndSettle();

    final changes =
        verify(
              () => repository.update(cluster.id, captureAny()),
            ).captured.single
            as ClusterChanges;
    expect(changes.importance, 0.75);
    expect(changes.title, isNull);
    expect(changes.description, isNull);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text(updated.title), findsOneWidget);
  });

  testWidgets('opens thought detail and confirms removal of a final member', (
    tester,
  ) async {
    final repository = _Repository();
    final cluster = _cluster();
    final member = ClusterMembership(
      clusterId: cluster.id,
      thoughtId: 'thought',
      entryId: 'entry',
      title: 'Visit the park',
      content: 'Pack lunch',
      type: 'idea',
      relevance: 0.8,
      createdAt: cluster.createdAt,
    );
    var removed = false;
    when(repository.list).thenAnswer((_) async => removed ? [] : [cluster]);
    when(() => repository.get(cluster.id)).thenAnswer((_) async {
      if (removed) throw ClusterFailure.missing;
      return cluster;
    });
    when(
      () => repository.listMembers(cluster.id),
    ).thenAnswer((_) async => [member]);
    when(
      () => repository.removeMember(cluster.id, member.thoughtId),
    ).thenAnswer((_) async {
      removed = true;
    });

    (String, String)? opened;
    await tester.pumpWidget(
      _app(
        repository,
        onOpenThought: (_, thought, entry) {
          opened = (thought, entry);
        },
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(cluster.title));
    await tester.pumpAndSettle();
    await tester.tap(find.text(member.title));
    expect(opened, ('thought', 'entry'));

    final remove = find.byTooltip('Remove from cluster');
    await tester.tap(remove);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();
    expect(removed, isFalse);

    await tester.tap(remove);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Remove from cluster'));
    await tester.pumpAndSettle();
    expect(removed, isTrue);
    expect(find.text('Cluster not found'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('No clusters yet'), findsOneWidget);
  });

  testWidgets('cluster deletion runs only after confirmation', (tester) async {
    final repository = _Repository();
    final cluster = _cluster();
    var listed = [cluster];
    when(repository.list).thenAnswer((_) async => listed);
    when(() => repository.get(cluster.id)).thenAnswer((_) async => cluster);
    when(() => repository.listMembers(cluster.id)).thenAnswer((_) async => []);
    when(() => repository.delete(cluster.id)).thenAnswer((_) async {
      listed = [];
    });

    await tester.pumpWidget(_app(repository, onOpenThought: (_, _, _) {}));
    await tester.pumpAndSettle();
    await tester.tap(find.text(cluster.title));
    await tester.pumpAndSettle();

    final delete = find.widgetWithText(TextButton, 'Delete cluster');
    await tester.tap(delete);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();
    verifyNever(() => repository.delete(cluster.id));
    expect(find.text(cluster.title), findsOneWidget);

    await tester.tap(delete);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete cluster'));
    await tester.pumpAndSettle();
    verify(() => repository.delete(cluster.id)).called(1);
    expect(find.text('Cluster not found'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('No clusters yet'), findsOneWidget);
  });
}

Widget _app(
  ClusterRepository repository, {
  Locale locale = const Locale('en'),
  String? clusterId,
  required OpenClusterThought onOpenThought,
}) => ProviderScope(
  overrides: [clusterRepositoryProvider.overrideWith((ref) => repository)],
  child: MaterialApp(
    locale: locale,
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    home: clusterId == null
        ? ClusterListPage(onOpenThought: onOpenThought)
        : ClusterDetailPage(clusterId: clusterId, onOpenThought: onOpenThought),
  ),
);

Cluster _cluster({String title = 'Weekend plans', double importance = 0.5}) =>
    Cluster(
      id: 'cluster',
      userId: 'owner',
      title: title,
      description: 'Ideas for Saturday',
      centroid: [0.5],
      importance: importance,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );

class _Repository extends Mock implements ClusterRepository {}

GetThoughtDetail _thoughtLookup(Object? Function(String) respond) =>
    GetThoughtDetail(
      RemoteClusterRepository(
        ClusterDataSource((method, path, {body}) async {
          expect(method, HttpMethod.get);
          expect(body, isNull);
          return respond(path);
        }),
      ),
    );

Map<String, Object?> _thoughtResponse(String id) => {
  'id': id,
  'entry_id': 'entry',
  'title': 'Current thought title',
  'content': 'Current thought content',
  'type': 'idea',
  'origin': 'manual',
  'review_status': 'accepted',
  'importance': 0.8,
  'source_start': 0,
  'source_end': 0,
  'entry_version': 1,
  'created_at': '2026-03-01T10:00:00Z',
  'updated_at': '2026-03-02T10:00:00Z',
};
