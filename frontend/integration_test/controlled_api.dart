import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mindgraph/app/app.dart';
import 'package:mindgraph/app/di/app_providers.dart';
import 'package:mindgraph/app/di/cognition_providers.dart';
import 'package:mindgraph/app/di/identity_providers.dart';
import 'package:mindgraph/app/di/insights_providers.dart';
import 'package:mindgraph/app/di/journal_providers.dart';
import 'package:mindgraph/app/di/mind_map_providers.dart';
import 'package:mindgraph/app/di/profile_providers.dart';
import 'package:mindgraph/core/network/dio_client.dart';
import 'package:mindgraph/features/cognition/infrastructure/remote_cognition_repository.dart';
import 'package:mindgraph/features/insights/application/get_thought_detail.dart';
import 'package:mindgraph/features/insights/infrastructure/cluster_data_source.dart';
import 'package:mindgraph/features/insights/infrastructure/remote_cluster_repository.dart';
import 'package:mindgraph/features/journal/infrastructure/entry_data_source.dart';
import 'package:mindgraph/features/journal/infrastructure/remote_entry_repository.dart';
import 'package:mindgraph/features/mind_map/infrastructure/graph_data_source.dart';
import 'package:mindgraph/features/mind_map/infrastructure/remote_graph_repository.dart';
import 'package:mindgraph/features/profile/infrastructure/profile_data_source.dart';
import 'package:mindgraph/features/profile/infrastructure/remote_profile_repository.dart';

import '../test/features/identity/fakes.dart';

/// Exercise real data sources, DTOs and repositories without platform storage
/// or network access. Authentication and protected requests share the adapter.
class ControlledApi implements HttpClientAdapter {
  final store = MemorySessionStore();
  final calls = <String>[];
  final unexpected = <String>[];
  final responses = <String, FutureOr<Object?> Function(RequestOptions)>{};

  int count(String call) => calls.where((item) => item == call).length;

  Future<ProviderContainer> mount(
    WidgetTester tester, {
    bool waitForSession = true,
  }) async {
    // These journeys wait for navigation to settle while the map is open.
    final dispatcher = tester.platformDispatcher;
    dispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      disableAnimations: true,
    );
    addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
    final client = createDioClient(
      baseUrl: 'https://api.example.test',
      adapter: this,
      readAccessToken: () async => store.saved?.accessToken,
    );
    addTearDown(client.close);
    addTearDown(() => expect(unexpected, isEmpty));
    Future<Object?> request(
      HttpMethod method,
      String path, {
      Map<String, Object?>? body,
      Map<String, String>? queryParameters,
      CancelToken? cancelToken,
    }) => client.request(
      method,
      path,
      body: body,
      queryParameters: queryParameters,
      cancelToken: cancelToken,
      authenticated: true,
    );

    final clusters = RemoteClusterRepository(ClusterDataSource(request));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          dioProvider.overrideWithValue(client),
          sessionStoreProvider.overrideWithValue(store),
          journalRepositoryProvider.overrideWith((ref) {
            final source = EntryDataSource(request);
            ref.onDispose(source.close);
            return RemoteEntryRepository(source);
          }),
          cognitionRepositoryProvider.overrideWithValue(
            RemoteCognitionRepository(CognitionDataSource(request)),
          ),
          clusterRepositoryProvider.overrideWith((ref) => clusters),
          getThoughtDetailProvider.overrideWith(
            (ref) => GetThoughtDetail(clusters),
          ),
          graphRepositoryProvider.overrideWith(
            (ref) => RemoteGraphRepository(GraphDataSource(request)),
          ),
          profileRepositoryProvider.overrideWith(
            (ref) => RemoteProfileRepository(ProfileDataSource(request)),
          ),
        ],
        child: const MindGraphApp(),
      ),
    );
    if (waitForSession) await tester.pumpAndSettle();
    return ProviderScope.containerOf(tester.element(find.byType(MindGraphApp)));
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.uri.path;
    final call = '${options.method} $path';
    calls.add(call);
    final respond = responses[call];
    if (respond == null ||
        (!path.startsWith('/auth/') &&
            options.headers['Authorization'] !=
                'Bearer ${store.saved?.accessToken}')) {
      unexpected.add(call);
      return ResponseBody.fromString('', 500);
    }
    final result = await respond(options);
    if (result is ResponseBody) return result;
    if (result == null) return ResponseBody.fromString('', 204);
    return ResponseBody.fromString(jsonEncode(result), 200);
  }

  @override
  void close({bool force = false}) {}
}
