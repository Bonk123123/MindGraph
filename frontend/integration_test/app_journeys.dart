import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mindgraph/app/di/app_providers.dart';
import 'package:mindgraph/app/di/identity_providers.dart';
import 'package:mindgraph/app/di/insights_providers.dart';
import 'package:mindgraph/features/identity/domain/session_tokens.dart';
import 'package:mindgraph/features/mind_map/presentation/graph_canvas.dart';
import 'package:mindgraph/features/mind_map/presentation/graph_viewport.dart';

import 'controlled_api.dart';

const _dates = {
  'created_at': '2026-01-01T12:00:00Z',
  'updated_at': '2026-01-01T12:00:00Z',
};

const _entry = {
  ..._dates,
  'id': 'entry-1',
  'version': 1,
  'content': 'Plant a garden',
  'status': 'pending',
};

const _thought = {
  ..._dates,
  'id': 'thought-1',
  'entry_id': 'entry-1',
  'title': 'Grow herbs',
  'content': 'Try basil',
  'origin': 'ai',
  'type': 'idea',
  'review_status': 'pending',
  'importance': 0.7,
  'source_start': 0,
  'source_end': 5,
  'entry_version': 1,
};

const _cluster = {
  ..._dates,
  'id': 'cluster-1',
  'user_id': 'user-1',
  'title': 'Gardening',
  'description': 'Plants',
  'importance': 0.7,
  'centroid': [0.1],
};

void _serveInsights(ControlledApi api, {required bool Function() hasCluster}) {
  api.responses.addAll({
    'GET /clusters': (_) => [if (hasCluster()) _cluster],
    'GET /graph': (_) => {
      'nodes': [
        if (hasCluster())
          {
            ..._cluster,
            'type': 'cluster',
            'content': '',
            'pinned': false,
            'position': {'x': 0, 'y': 0},
          },
      ],
      'edges': [],
    },
  });
}

void _expectInsightReads(ControlledApi api, int count) {
  expect(api.count('GET /clusters'), count);
  expect(api.count('GET /graph'), count);
}

void _serveProcessingEntry(
  ControlledApi api, {
  required bool Function() ready,
}) {
  _serveInsights(api, hasCluster: ready);
  api.responses.addAll({
    'POST /auth/login': (_) => _tokens('ada'),
    'GET /entries/entry-1': (_) => {
      ..._entry,
      'status': ready() ? 'processed' : 'processing',
    },
    'GET /entries/entry-1/thoughts': (_) => ready() ? [_thought] : [],
  });
}

Map<String, Object> _tokens(String user) => {
  'access_token': 'access-$user',
  'refresh_token': 'refresh-$user',
  'token_type': 'Bearer',
  'expires_in': 3600,
};

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _login(
  WidgetTester tester, {
  String email = 'ada@example.test',
}) async {
  final fields = find.byType(TextFormField);
  await tester.enterText(fields.at(0), email);
  await tester.enterText(fields.at(1), 'password');
  await _tap(tester, find.widgetWithText(FilledButton, 'Sign in'));
}

// Keep both views mounted under the destination so a refresh has subscribers.
Future<void> _openWithInsights(
  WidgetTester tester,
  ControlledApi api,
  String destination, {
  required bool hasCluster,
}) async {
  final container = await api.mount(tester);
  final router = container.read(routerProvider);
  api.responses.putIfAbsent(
    'GET /entries',
    () =>
        (_) => [],
  );
  await _login(tester);
  _expectGraph(tester, hasCluster: hasCluster);
  if (destination == '/journal' || destination == '/graph') {
    // The workspace keeps the graph mounted when switching tabs.
    final clusters = container.listen(clusterListProvider, (_, _) {});
    addTearDown(clusters.close);
    await tester.pumpAndSettle();
    _expectInsightReads(api, 1);
    if (destination == '/journal') await _tap(tester, find.text('Entries'));
    return;
  }
  unawaited(router.push<void>('/clusters'));
  await tester.pumpAndSettle();
  _expectClusters(hasCluster: hasCluster);
  _expectInsightReads(api, 1);
  unawaited(router.push<void>(destination));
  await tester.pumpAndSettle();
}

Future<void> _submitNewEntry(WidgetTester tester, ControlledApi api) async {
  await _openWithInsights(tester, api, '/graph', hasCluster: false);
  await tester.enterText(find.byType(TextField), 'Plant a garden');
  await _tap(tester, find.byTooltip('Send entry'));
  expect(find.text('Processing your entry…'), findsOneWidget);
  expect(
    tester.widget<TextField>(find.byType(TextField)).controller!.text,
    isEmpty,
  );
  await _tap(tester, find.text('Entries'));
  expect(find.byType(TextField), findsNothing);
  expect(find.byTooltip('New entry'), findsNothing);
  expect(find.text('Plant a garden'), findsOneWidget);
}

void _expectClusters({required bool hasCluster}) {
  final label = hasCluster ? 'Gardening' : 'No clusters yet';
  expect(find.text(label), findsOneWidget);
}

void _expectGraph(WidgetTester tester, {required bool hasCluster}) {
  if (hasCluster) {
    final graph = tester.widget<GraphCanvas>(find.byType(GraphCanvas));
    expect(graph.snapshot.graph.nodes['cluster-1']!.title, 'Gardening');
  } else {
    expect(find.text('No nodes yet'), findsOneWidget);
  }
}

Future<void> _checkInsights(
  WidgetTester tester, {
  required bool hasCluster,
}) async {
  if (find.text('Entries').evaluate().isNotEmpty) {
    await _tap(tester, find.text('Map'));
    _expectGraph(tester, hasCluster: hasCluster);
    await _tap(tester, find.byTooltip('Show menu'));
    await _tap(tester, find.text('Clusters'));
    _expectClusters(hasCluster: hasCluster);
    return;
  }
  await tester.pageBack();
  await tester.pumpAndSettle();
  _expectClusters(hasCluster: hasCluster);
  await tester.pageBack();
  await tester.pumpAndSettle();
  _expectGraph(tester, hasCluster: hasCluster);
}

Future<void> _startReviewDuringProcessing(
  WidgetTester tester,
  ControlledApi api,
  Completer<Object?> write, {
  required bool Function() ready,
}) async {
  _serveProcessingEntry(api, ready: ready);
  api.responses.addAll({
    'GET /entries/entry-1/thoughts': (_) => [
      {
        ..._thought,
        'review_status': write.isCompleted ? 'accepted' : 'pending',
      },
      if (ready()) {..._thought, 'id': 'thought-2', 'title': 'Plant tomatoes'},
    ],
    'PATCH /thoughts/thought-1': (request) {
      expect(jsonDecode(request.data as String), {'review_status': 'accepted'});
      return write.future;
    },
  });
  await _openWithInsights(
    tester,
    api,
    '/entries/entry-1/thoughts',
    hasCluster: false,
  );
  await _tap(tester, find.text('Review'));
  await _tap(tester, find.text('Accepted'));
  expect(api.count('PATCH /thoughts/thought-1'), 1);
  expect(api.count('GET /entries/entry-1/thoughts'), 1);
  _expectInsightReads(api, 1);
}

Future<void> _checkReviewedAndGeneratedThoughts(
  WidgetTester tester,
  ControlledApi api,
) async {
  await tester.pump(const Duration(seconds: 2));
  await tester.pumpAndSettle();
  expect(find.text('Grow herbs'), findsOneWidget);
  expect(find.textContaining('Accepted'), findsOneWidget);
  expect(find.text('Plant tomatoes'), findsOneWidget);
  expect(find.text('Thought extraction is in progress'), findsNothing);
  expect(api.count('GET /entries/entry-1/thoughts'), 2);
  expect(api.count('PATCH /thoughts/thought-1'), 1);
  _expectInsightReads(api, 3);
  await _checkInsights(tester, hasCluster: true);
  _expectInsightReads(api, 3);
}

Future<void> _leaveDuringThoughtWrite(
  WidgetTester tester,
  ControlledApi api,
  Completer<Object?> write, {
  required bool deleting,
}) async {
  final request = deleting
      ? 'DELETE /thoughts/thought-1'
      : 'PATCH /thoughts/thought-1';
  api.responses.addAll({
    'POST /auth/login': (_) => _tokens('ada'),
    'GET /entries/entry-1': (_) => {..._entry, 'status': 'processed'},
    'GET /entries/entry-1/thoughts': (_) => [_thought],
    request: (options) {
      if (!deleting) {
        expect(jsonDecode(options.data as String), {
          'review_status': 'accepted',
        });
      }
      return write.future;
    },
  });
  await _openWithInsights(
    tester,
    api,
    '/entries/entry-1/thoughts',
    hasCluster: deleting,
  );
  if (deleting) {
    await _tap(tester, find.widgetWithText(TextButton, 'Delete'));
    await _tap(tester, find.widgetWithText(FilledButton, 'Delete'));
  } else {
    await _tap(tester, find.text('Review'));
    await _tap(tester, find.text('Accepted'));
  }
  expect(api.count(request), 1);
  await tester.pageBack();
  await tester.pumpAndSettle();
  await tester.pump();
  expect(find.text('Entry thoughts', skipOffstage: false), findsNothing);
  expect(write.isCompleted, isFalse);
  _expectClusters(hasCluster: deleting);
  _expectInsightReads(api, 1);
}

void appJourneys() {
  setUp(() {
    final dispatcher = TestWidgetsFlutterBinding.instance.platformDispatcher;
    dispatcher.localesTestValue = const [Locale('en')];
    addTearDown(dispatcher.clearLocalesTestValue);
  });

  testWidgets(
    'registration resumes a protected link and logout clears the session',
    (tester) async {
      final api = ControlledApi();
      api.responses.addAll({
        'POST /auth/register': (request) {
          expect(jsonDecode(request.data as String), {
            'username': 'Ada',
            'email': 'ada@example.test',
            'password': 'password',
          });
          return _tokens('ada');
        },
        'GET /thoughts/thought-1': (_) => _thought,
        'POST /auth/logout': (_) => null,
      });
      api.responses['GET /entries'] = (_) => [];
      api.responses['GET /graph'] = (_) => {'nodes': [], 'edges': []};
      final container = await api.mount(tester);
      final router = container.read(routerProvider);
      const destination = '/thoughts/thought-1?source=graph';
      router.go(destination);
      await tester.pumpAndSettle();
      expect(api.calls, isEmpty);
      expect(
        router.routeInformationProvider.value.uri.queryParameters['from'],
        destination,
      );
      await _tap(tester, find.widgetWithText(TextButton, 'Register'));
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'Ada');
      await tester.enterText(fields.at(1), 'ada@example.test');
      await tester.enterText(fields.at(2), 'password');
      await _tap(tester, find.widgetWithText(FilledButton, 'Register'));
      expect(router.routeInformationProvider.value.uri.toString(), destination);
      expect(find.text('Grow herbs'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await _tap(tester, find.byTooltip('Show menu'));
      await _tap(tester, find.text('Sign out'));
      expect(container.read(sessionControllerProvider).sessionId, isNull);
      expect(api.store.saved, isNull);
      expect(api.count('POST /auth/logout'), 1);
      router.go(destination);
      await tester.pumpAndSettle();
      expect(find.text('Grow herbs'), findsNothing);
      expect(api.count('GET /thoughts/thought-1'), 1);
    },
  );

  testWidgets(
    'restoration protects search and late results stay with their owner',
    (tester) async {
      final api = ControlledApi();
      final restoration = Completer<SessionTokens?>();
      final oldSearch = Completer<Object?>();
      api.store.onRead = () => restoration.future;
      api.responses.addAll({
        'POST /search': (request) {
          final query = jsonDecode(request.data as String)['query'];
          if (request.headers['Authorization'] == 'Bearer access-ada') {
            expect(query, 'herbs');
            return oldSearch.future;
          }
          expect(request.headers['Authorization'], 'Bearer access-ben');
          expect(query, 'trees');
          return [];
        },
        'POST /auth/login': (request) {
          expect(
            jsonDecode(request.data as String)['email'],
            'ben@example.test',
          );
          return _tokens('ben');
        },
      });
      final container = await api.mount(tester, waitForSession: false);
      final router = container.read(routerProvider);
      router.go('/thoughts/search');
      await tester.pump();
      expect(
        container.read(sessionControllerProvider).status,
        SessionStatus.restoring,
      );
      expect(
        router.routeInformationProvider.value.uri.path,
        '/thoughts/search',
      );
      expect(find.byType(TextField), findsNothing);
      expect(api.calls, isEmpty);

      api.store.saved = SessionTokens(
        accessToken: 'access-ada',
        refreshToken: 'refresh-ada',
        accessExpiresAt: DateTime.utc(2100),
      );
      restoration.complete(api.store.saved);
      await tester.pumpAndSettle();
      expect(
        router.routeInformationProvider.value.uri.path,
        '/thoughts/search',
      );
      expect(
        container.read(sessionControllerProvider).status,
        SessionStatus.signedIn,
      );
      final field = find.byType(TextField);
      await tester.enterText(field, 'herbs');
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(field).controller!.text, 'herbs');
      final adaSession = container.read(sessionControllerProvider).sessionId;
      expect(adaSession, isNotNull);
      // The loading indicator keeps animating until Ada's response arrives.
      await tester.tap(find.widgetWithText(FilledButton, 'Search'));
      // Run Dio's dispatch timer while Ada's response is still pending.
      await tester.pump(Duration.zero);
      expect(api.count('POST /search'), 1);
      expect(find.text('Searching thoughts'), findsOneWidget);
      expect(oldSearch.isCompleted, isFalse);

      final session = container.read(sessionControllerProvider.notifier);
      await session.invalidateLocalSession();
      await tester.pumpAndSettle();
      expect(api.store.saved, isNull);
      expect(find.text('Searching thoughts'), findsNothing);
      expect(
        router.routeInformationProvider.value.uri.queryParameters['from'],
        '/thoughts/search',
      );
      await _login(tester, email: 'ben@example.test');
      expect(
        router.routeInformationProvider.value.uri.path,
        '/thoughts/search',
      );
      final benSession = container.read(sessionControllerProvider).sessionId;
      expect(benSession, isNotNull);
      expect(benSession, isNot(same(adaSession)));
      final search = tester.widget<TextField>(field);
      expect(search.controller!.text, isEmpty);
      await tester.enterText(field, 'trees');
      await tester.pumpAndSettle();
      await tester.showKeyboard(field);
      final editable = tester.widget<EditableText>(find.byType(EditableText));
      expect(editable.focusNode.hasFocus, isTrue);
      expect(editable.controller.text, 'trees');
      expect(editable.textInputAction, TextInputAction.search);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(api.count('POST /search'), 2);
      expect(find.text('No matching thoughts'), findsOneWidget);

      oldSearch.complete([
        {'thought': _thought, 'similarity': 0.9},
      ]);
      await tester.pumpAndSettle();
      expect(
        container.read(sessionControllerProvider).sessionId,
        same(benSession),
      );
      expect(find.text('Grow herbs'), findsNothing);
      expect(find.text('No matching thoughts'), findsOneWidget);
      expect(tester.widget<TextField>(field).controller!.text, 'trees');
      expect(api.count('POST /search'), 2);
    },
  );

  testWidgets('journal creation polls the entry and opens generated thoughts', (
    tester,
  ) async {
    final api = ControlledApi();
    var status = 'pending';
    _serveInsights(api, hasCluster: () => status == 'processed');
    api.responses.addAll({
      'POST /auth/login': (_) => _tokens('ada'),
      'GET /entries': (_) => [],
      'POST /entries': (request) {
        expect(jsonDecode(request.data as String), {
          'content': 'Plant a garden',
        });
        return _entry;
      },
      'GET /entries/entry-1': (_) => {..._entry, 'status': status},
      'GET /entries/entry-1/thoughts': (_) => [
        if (status == 'processed') _thought,
      ],
    });
    await _submitNewEntry(tester, api);
    expect(find.text('Pending'), findsOneWidget);
    await _tap(tester, find.text('Plant a garden'));
    _expectInsightReads(api, 1);
    expect(api.count('GET /entries/entry-1/thoughts'), 0);

    final pendingReads = api.count('GET /entries/entry-1');
    expect(pendingReads, 1);
    status = 'processing';
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('Processing'), findsOneWidget);
    expect(api.count('GET /entries/entry-1'), pendingReads + 1);
    _expectInsightReads(api, 1);
    expect(api.count('GET /entries/entry-1/thoughts'), 0);
    status = 'processed';
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('Processed'), findsOneWidget);
    // The poll observes completion, then the badge reads the thought source.
    expect(api.count('GET /entries/entry-1'), pendingReads + 3);
    _expectInsightReads(api, 2);
    expect(api.count('GET /entries/entry-1/thoughts'), 1);
    await _tap(tester, find.text('Open entry thoughts (1)'));
    expect(find.text('Grow herbs'), findsOneWidget);
    expect(find.text('Extracted thoughts'), findsOneWidget);
    expect(api.count('GET /entries/entry-1/thoughts'), 1);
    _expectInsightReads(api, 2);
  });

  testWidgets('first detail read after creation can already be processed', (
    tester,
  ) async {
    final api = ControlledApi();
    var processed = false;
    _serveInsights(api, hasCluster: () => processed);
    api.responses.addAll({
      'POST /auth/login': (_) => _tokens('ada'),
      'GET /entries': (_) => [
        if (processed) {..._entry, 'status': 'processed'},
      ],
      'POST /entries': (_) => _entry,
      'GET /entries/entry-1': (_) {
        if (!processed) {
          // Complete processing only after both views read the pending state.
          _expectInsightReads(api, 1);
          processed = true;
        }
        return {..._entry, 'status': 'processed'};
      },
      'GET /entries/entry-1/thoughts': (_) => [_thought],
    });

    await _submitNewEntry(tester, api);
    await _tap(tester, find.text('Plant a garden'));
    expect(find.text('Processed'), findsOneWidget);
    expect(find.text('Open entry thoughts (1)'), findsOneWidget);
    // The detail and the thoughts badge each read the entry once.
    expect(api.count('GET /entries/entry-1'), 2);
    expect(api.count('GET /entries/entry-1/thoughts'), 1);
    _expectInsightReads(api, 2);

    // With reduced motion the confirmation stays visible until its timer ends.
    await tester.pump(const Duration(seconds: 2));
    await _tap(tester, find.text('Open entry thoughts (1)'));
    expect(find.text('Grow herbs'), findsOneWidget);
    expect(api.count('GET /entries/entry-1/thoughts'), 1);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Processed'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Plant a garden'), findsOneWidget);

    // A later read of the same processed entry is not another completion.
    await _tap(tester, find.text('Plant a garden'));
    expect(find.text('Processed'), findsOneWidget);
    _expectInsightReads(api, 2);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await _checkInsights(tester, hasCluster: true);
    _expectInsightReads(api, 2);
  });

  testWidgets('retrying a failed first detail read observes completion', (
    tester,
  ) async {
    final api = ControlledApi();
    var processed = false;
    _serveInsights(api, hasCluster: () => processed);
    api.responses.addAll({
      'POST /auth/login': (_) => _tokens('ada'),
      'GET /entries': (_) => [
        if (processed) {..._entry, 'status': 'processed'},
      ],
      'POST /entries': (_) => _entry,
      'GET /entries/entry-1': (_) {
        if (!processed) return ResponseBody.fromString('', 503);
        return {..._entry, 'status': 'processed'};
      },
      'GET /entries/entry-1/thoughts': (_) => [_thought],
    });

    await _submitNewEntry(tester, api);
    await _tap(tester, find.text('Plant a garden'));
    expect(find.text('The journal request failed.'), findsOneWidget);
    expect(api.count('GET /entries/entry-1'), 1);
    expect(api.count('GET /entries/entry-1/thoughts'), 0);
    _expectInsightReads(api, 1);

    processed = true;
    await _tap(tester, find.text('Try again'));
    expect(find.text('Processed'), findsOneWidget);
    expect(find.text('Open entry thoughts (1)'), findsOneWidget);
    expect(api.count('POST /entries'), 1);
    expect(api.count('GET /entries/entry-1/thoughts'), 1);
    _expectInsightReads(api, 2);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await _checkInsights(tester, hasCluster: true);
    _expectInsightReads(api, 2);
  });

  testWidgets('returning to a pending creation refreshes only its completion', (
    tester,
  ) async {
    final api = ControlledApi();
    var processed = false;
    final other = {
      ..._entry,
      'id': 'entry-2',
      'content': 'Plan a trip',
      'status': 'processed',
    };
    _serveInsights(api, hasCluster: () => processed);
    api.responses.addAll({
      'POST /auth/login': (_) => _tokens('ada'),
      'GET /entries': (_) => [
        other,
        if (api.count('POST /entries') > 0) _entry,
      ],
      'POST /entries': (_) => _entry,
      'GET /entries/entry-1': (_) => {
        ..._entry,
        'status': processed ? 'processed' : 'pending',
      },
      'GET /entries/entry-1/thoughts': (_) => [_thought],
      'GET /entries/entry-2': (_) => other,
      'GET /entries/entry-2/thoughts': (_) => [],
    });

    await _submitNewEntry(tester, api);
    expect(find.text('Pending'), findsOneWidget);
    _expectInsightReads(api, 1);
    processed = true;

    await _tap(tester, find.text('Plan a trip'));
    expect(find.text('Processed'), findsOneWidget);
    _expectInsightReads(api, 1);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await _tap(tester, find.text('Plant a garden'));
    expect(find.text('Open entry thoughts (1)'), findsOneWidget);
    _expectInsightReads(api, 2);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await _checkInsights(tester, hasCluster: true);
    _expectInsightReads(api, 2);
  });

  for (final reopen in [false, true]) {
    testWidgets(
      'a saved edit refreshes insights and replaces generated thoughts (reopen: $reopen)',
      (tester) async {
        final api = ControlledApi();
        var entry = {..._entry, 'status': 'processed'};
        var rejectEdit = true;
        _serveInsights(api, hasCluster: () => entry['version'] == 1);
        api.responses.addAll({
          'POST /auth/login': (_) => _tokens('ada'),
          'GET /entries': (_) => [entry],
          'GET /entries/entry-1': (_) => entry,
          'PATCH /entries/entry-1': (request) {
            expect(jsonDecode(request.data as String), {
              'content': 'Plant tomatoes',
            });
            if (rejectEdit) return ResponseBody.fromString('', 400);
            entry = {
              ...entry,
              'content': 'Plant tomatoes',
              'version': 2,
              'status': 'pending',
            };
            return entry;
          },
          'GET /entries/entry-1/thoughts': (_) => [
            if (entry['version'] == 1)
              _thought
            else if (entry['status'] == 'processed')
              {
                ..._thought,
                'id': 'thought-2',
                'title': 'Grow tomatoes',
                'content': 'Try cherry tomatoes',
                'entry_version': 2,
              },
          ],
        });
        await _openWithInsights(tester, api, '/journal', hasCluster: true);
        await _tap(tester, find.text('Plant a garden'));
        expect(find.text('Open entry thoughts (1)'), findsOneWidget);
        await _tap(tester, find.byTooltip('Edit entry'));
        await tester.enterText(find.byType(TextField), 'Plant tomatoes');
        await _tap(tester, find.text('Save'));
        expect(find.text('The journal request was rejected.'), findsOneWidget);
        _expectInsightReads(api, 1);
        expect(api.count('GET /entries/entry-1/thoughts'), 1);

        rejectEdit = false;
        await _tap(tester, find.text('Save'));
        expect(find.text('Pending'), findsOneWidget);
        expect(find.text('Open entry thoughts'), findsOneWidget);
        _expectInsightReads(api, 2);
        // The new version has no generated thoughts while processing is pending.
        expect(api.count('GET /entries/entry-1/thoughts'), 1);

        if (reopen) {
          await tester.pageBack();
          await tester.pumpAndSettle();
          expect(find.text('Pending'), findsOneWidget);
          _expectInsightReads(api, 2);
        }
        entry = {...entry, 'status': 'processed'};
        if (reopen) {
          await _tap(tester, find.text('Plant tomatoes'));
        } else {
          await tester.pump(const Duration(seconds: 2));
          await tester.pumpAndSettle();
        }
        _expectInsightReads(api, 3);
        expect(api.count('GET /entries/entry-1/thoughts'), 2);
        await _tap(tester, find.text('Open entry thoughts (1)'));
        expect(find.text('Grow tomatoes'), findsOneWidget);
        expect(find.text('Grow herbs'), findsNothing);
        expect(api.count('GET /entries/entry-1/thoughts'), 2);
        _expectInsightReads(api, 3);
      },
    );
  }

  testWidgets('processing refreshes open views and reloads the thoughts page', (
    tester,
  ) async {
    final api = ControlledApi();
    var ready = false;
    _serveProcessingEntry(api, ready: () => ready);
    await _openWithInsights(
      tester,
      api,
      '/entries/entry-1/thoughts',
      hasCluster: false,
    );
    expect(find.text('Thought extraction is in progress'), findsOneWidget);
    expect(api.count('GET /entries/entry-1/thoughts'), 1);
    _expectInsightReads(api, 1);
    ready = true;
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(api.count('GET /entries/entry-1/thoughts'), 2);
    expect(find.text('Grow herbs'), findsOneWidget);
    _expectInsightReads(api, 2);
    await _checkInsights(tester, hasCluster: true);
    _expectInsightReads(api, 2);
  });

  testWidgets('a 503 on the first thoughts status poll retries automatically', (
    tester,
  ) async {
    final api = ControlledApi();
    var ready = false;
    _serveProcessingEntry(api, ready: () => ready);
    const entry = 'GET /entries/entry-1';
    const thoughts = 'GET /entries/entry-1/thoughts';
    api.responses[entry] = (_) {
      // The thoughts source loads first. Only the separate status poll fails.
      if (api.count(entry) == 2) return ResponseBody.fromString('', 503);
      return {..._entry, 'status': ready ? 'processed' : 'pending'};
    };

    await _openWithInsights(
      tester,
      api,
      '/entries/entry-1/thoughts',
      hasCluster: false,
    );
    expect(find.text('Thought extraction is queued'), findsOneWidget);
    expect(api.count(entry), 2);
    expect(api.count(thoughts), 1);
    _expectInsightReads(api, 1);

    ready = true;
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    // The retry sees completion and the thoughts reload reads its source.
    expect(api.count(entry), 4);
    expect(api.count(thoughts), 2);
    expect(find.text('Grow herbs'), findsOneWidget);
    expect(find.text('Thought extraction is queued'), findsNothing);
    _expectInsightReads(api, 2);

    await tester.pump(const Duration(seconds: 4));
    expect(api.count(entry), 4);
    expect(api.count(thoughts), 2);
    await _checkInsights(tester, hasCluster: true);
    _expectInsightReads(api, 2);
  });

  testWidgets('repeated 503s recover through processing before completion', (
    tester,
  ) async {
    final api = ControlledApi();
    var ready = false;
    _serveProcessingEntry(api, ready: () => ready);
    const entry = 'GET /entries/entry-1';
    const thoughts = 'GET /entries/entry-1/thoughts';
    api.responses[entry] = (_) {
      final read = api.count(entry);
      if (read == 1) return _entry;
      if (read <= 3) return ResponseBody.fromString('', 503);
      return {..._entry, 'status': ready ? 'processed' : 'processing'};
    };

    await _openWithInsights(
      tester,
      api,
      '/entries/entry-1/thoughts',
      hasCluster: false,
    );
    expect(api.count(entry), 2);
    expect(api.count(thoughts), 1);
    _expectInsightReads(api, 1);

    // The first retry fails. The second gives the journal controller an
    // entry to poll, but neither response should reload generated results.
    for (final reads in [3, 4]) {
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(api.count(entry), reads);
      expect(api.count(thoughts), 1);
      expect(find.text('Thought extraction is queued'), findsOneWidget);
      _expectInsightReads(api, 1);
    }

    ready = true;
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(api.count(entry), 6);
    expect(api.count(thoughts), 2);
    expect(find.text('Grow herbs'), findsOneWidget);
    expect(find.text('Thought extraction is queued'), findsNothing);
    _expectInsightReads(api, 2);
    await _checkInsights(tester, hasCluster: true);
    _expectInsightReads(api, 2);
  });

  testWidgets('leaving thoughts cancels the retry after the first poll fails', (
    tester,
  ) async {
    final api = ControlledApi();
    _serveProcessingEntry(api, ready: () => false);
    const entry = 'GET /entries/entry-1';
    api.responses[entry] = (_) =>
        api.count(entry) == 1 ? _entry : ResponseBody.fromString('', 503);

    await _openWithInsights(
      tester,
      api,
      '/entries/entry-1/thoughts',
      hasCluster: false,
    );
    expect(find.text('Thought extraction is queued'), findsOneWidget);
    expect(api.count(entry), 2);

    await tester.pageBack();
    await tester.pumpAndSettle();
    _expectClusters(hasCluster: false);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(api.count(entry), 2);
    expect(api.count('GET /entries/entry-1/thoughts'), 1);
    _expectInsightReads(api, 1);
  });

  testWidgets('manual refresh observes completion before the next poll', (
    tester,
  ) async {
    final api = ControlledApi();
    var ready = false;
    _serveProcessingEntry(api, ready: () => ready);
    await _openWithInsights(
      tester,
      api,
      '/entries/entry-1/thoughts',
      hasCluster: false,
    );
    expect(find.text('Thought extraction is in progress'), findsOneWidget);
    expect(api.count('GET /entries/entry-1/thoughts'), 1);
    _expectInsightReads(api, 1);

    // A poll followed by a thoughts reload would read the entry twice.
    final entryReads = api.count('GET /entries/entry-1');
    ready = true;
    await _tap(tester, find.byTooltip('Refresh thoughts'));
    expect(find.text('Grow herbs'), findsOneWidget);
    expect(api.count('GET /entries/entry-1'), entryReads + 1);
    expect(api.count('GET /entries/entry-1/thoughts'), 2);
    _expectInsightReads(api, 2);

    await _tap(tester, find.byTooltip('Refresh thoughts'));
    expect(api.count('GET /entries/entry-1'), entryReads + 2);
    expect(api.count('GET /entries/entry-1/thoughts'), 3);
    _expectInsightReads(api, 2);
    await _checkInsights(tester, hasCluster: true);
    _expectInsightReads(api, 2);
  });

  testWidgets('retry after a failed thoughts refresh observes completion', (
    tester,
  ) async {
    final api = ControlledApi();
    var ready = false;
    _serveProcessingEntry(api, ready: () => ready);
    await _openWithInsights(
      tester,
      api,
      '/entries/entry-1/thoughts',
      hasCluster: false,
    );
    expect(find.text('Thought extraction is in progress'), findsOneWidget);
    final entryReads = api.count('GET /entries/entry-1');
    const thoughts = 'GET /entries/entry-1/thoughts';
    expect(api.count(thoughts), 1);

    // The entry read succeeds, but the generated thoughts are unavailable.
    ready = true;
    api.responses[thoughts] = (_) => ResponseBody.fromString('', 503);
    await _tap(tester, find.byTooltip('Refresh thoughts'));
    expect(find.text('Could not load entry thoughts'), findsOneWidget);
    expect(api.count('GET /entries/entry-1'), entryReads + 1);
    expect(api.count(thoughts), 2);
    _expectInsightReads(api, 1);

    api.responses[thoughts] = (_) => [_thought];
    await _tap(tester, find.text('Retry'));
    expect(find.text('Grow herbs'), findsOneWidget);
    expect(api.count('GET /entries/entry-1'), entryReads + 2);
    expect(api.count(thoughts), 3);
    _expectInsightReads(api, 2);
    await _checkInsights(tester, hasCluster: true);
    _expectInsightReads(api, 2);
  });

  testWidgets('unopened insights stay lazy through processing and logout', (
    tester,
  ) async {
    final api = ControlledApi();
    var ready = false;
    _serveProcessingEntry(api, ready: () => ready);
    final container = await api.mount(tester);
    container.read(routerProvider).go('/entries/entry-1/thoughts');
    await tester.pumpAndSettle();
    await _login(tester);
    expect(find.text('Thought extraction is in progress'), findsOneWidget);
    _expectInsightReads(api, 0);
    ready = true;
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(api.count('GET /entries/entry-1/thoughts'), 2);
    expect(find.text('Grow herbs'), findsOneWidget);
    _expectInsightReads(api, 0);
    await container
        .read(sessionControllerProvider.notifier)
        .invalidateLocalSession();
    await tester.pumpAndSettle();
    expect(find.text('Grow herbs'), findsNothing);
    expect(find.widgetWithText(FilledButton, 'Sign in'), findsOneWidget);
    _expectInsightReads(api, 0);
  });

  testWidgets('confirmed journal deletion removes the cluster and graph node', (
    tester,
  ) async {
    final api = ControlledApi();
    var deleted = false;
    _serveInsights(api, hasCluster: () => !deleted);
    api.responses.addAll({
      'POST /auth/login': (_) => _tokens('ada'),
      'GET /entries': (_) => [if (!deleted) _entry],
      'GET /entries/entry-1': (_) =>
          deleted ? ResponseBody.fromString('', 404) : _entry,
      'DELETE /entries/entry-1': (_) {
        deleted = true;
        return null;
      },
    });
    await _openWithInsights(tester, api, '/journal', hasCluster: true);
    await _tap(tester, find.text('Plant a garden'));
    await _tap(tester, find.byTooltip('Delete'));
    await _tap(tester, find.text('Cancel'));
    expect(api.count('DELETE /entries/entry-1'), 0);
    _expectInsightReads(api, 1);

    await _tap(tester, find.byTooltip('Delete'));
    await _tap(tester, find.widgetWithText(FilledButton, 'Delete'));
    expect(api.count('DELETE /entries/entry-1'), 1);
    expect(find.text('No entries'), findsOneWidget);
    _expectInsightReads(api, 2);
    await _checkInsights(tester, hasCluster: false);
    _expectInsightReads(api, 2);
  });

  testWidgets('a deleted entry clears its thoughts and stops polling', (
    tester,
  ) async {
    final api = ControlledApi();
    var deleted = false;
    _serveInsights(api, hasCluster: () => !deleted);
    api.responses.addAll({
      'POST /auth/login': (_) => _tokens('ada'),
      'GET /entries/entry-1': (_) => deleted
          ? ResponseBody.fromString('', 404)
          : {..._entry, 'status': 'processing'},
      'GET /entries/entry-1/thoughts': (_) => [_thought],
    });
    final container = await api.mount(tester);
    container.read(routerProvider).go('/entries/entry-1/thoughts');
    await tester.pumpAndSettle();
    expect(api.calls, isEmpty);
    await _login(tester);
    expect(find.text('Grow herbs'), findsOneWidget);
    expect(find.text('Thought extraction is in progress'), findsOneWidget);
    expect(api.count('GET /entries/entry-1/thoughts'), 1);
    _expectInsightReads(api, 0);

    deleted = true;
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(
      find.text('This entry or thought is no longer available.'),
      findsOneWidget,
    );
    expect(find.text('Grow herbs'), findsNothing);
    expect(find.text('Retry'), findsOneWidget);
    final reads = api.count('GET /entries/entry-1');
    await tester.pump(const Duration(seconds: 4));
    expect(api.count('GET /entries/entry-1'), reads);
    expect(api.count('GET /entries/entry-1/thoughts'), 1);
    _expectInsightReads(api, 0);
    // The first visit must reflect the deletion even without an eager reload.
    final router = container.read(routerProvider);
    api.responses['GET /entries'] = (_) => [];
    router.go('/clusters');
    await tester.pumpAndSettle();
    _expectClusters(hasCluster: false);
    router.go('/graph');
    await tester.pumpAndSettle();
    _expectGraph(tester, hasCluster: false);
    _expectInsightReads(api, 1);
  });

  testWidgets('a pending review cannot hide newly generated thoughts', (
    tester,
  ) async {
    final api = ControlledApi();
    final write = Completer<Object?>();
    var ready = false;
    await _startReviewDuringProcessing(tester, api, write, ready: () => ready);
    ready = true;
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(api.count('GET /entries/entry-1/thoughts'), 1);
    _expectInsightReads(api, 2);
    write.complete({..._thought, 'review_status': 'accepted'});
    await tester.pumpAndSettle();
    expect(find.textContaining('Accepted'), findsOneWidget);
    expect(find.text('Plant tomatoes'), findsNothing);
    expect(api.count('GET /entries/entry-1/thoughts'), 1);
    _expectInsightReads(api, 3);
    await _checkReviewedAndGeneratedThoughts(tester, api);
  });

  testWidgets('review confirmation before completion keeps polling active', (
    tester,
  ) async {
    final api = ControlledApi();
    final write = Completer<Object?>();
    var ready = false;
    await _startReviewDuringProcessing(tester, api, write, ready: () => ready);

    write.complete({..._thought, 'review_status': 'accepted'});
    await tester.pumpAndSettle();
    expect(find.textContaining('Accepted'), findsOneWidget);
    expect(find.text('Thought extraction is in progress'), findsOneWidget);
    expect(api.count('GET /entries/entry-1/thoughts'), 1);
    _expectInsightReads(api, 2);

    ready = true;
    await _checkReviewedAndGeneratedThoughts(tester, api);
  });

  for (final deleting in [false, true]) {
    final action = deleting ? 'deletion' : 'review';
    testWidgets('a confirmed thought $action refreshes insights after Back', (
      tester,
    ) async {
      final api = ControlledApi();
      final write = Completer<Object?>();
      var hasCluster = deleting;
      _serveInsights(api, hasCluster: () => hasCluster);
      await _leaveDuringThoughtWrite(tester, api, write, deleting: deleting);

      hasCluster = !deleting;
      write.complete(
        deleting ? null : {..._thought, 'review_status': 'accepted'},
      );
      await tester.pumpAndSettle();
      _expectInsightReads(api, 2);
      _expectClusters(hasCluster: hasCluster);
      await tester.pageBack();
      await tester.pumpAndSettle();
      _expectGraph(tester, hasCluster: hasCluster);
      _expectInsightReads(api, 2);
    });

    testWidgets('a failed thought $action after Back leaves insights intact', (
      tester,
    ) async {
      final api = ControlledApi();
      final write = Completer<Object?>();
      _serveInsights(api, hasCluster: () => deleting);
      await _leaveDuringThoughtWrite(tester, api, write, deleting: deleting);

      write.complete(ResponseBody.fromString('', 503));
      await tester.pumpAndSettle();
      _expectInsightReads(api, 1);
      _expectClusters(hasCluster: deleting);
      await tester.pageBack();
      await tester.pumpAndSettle();
      _expectGraph(tester, hasCluster: deleting);
      _expectInsightReads(api, 1);
    });
  }

  testWidgets('reopening thoughts during a review shows its confirmed result', (
    tester,
  ) async {
    final api = ControlledApi();
    final write = Completer<Object?>();
    _serveInsights(api, hasCluster: () => write.isCompleted);
    await _leaveDuringThoughtWrite(tester, api, write, deleting: false);

    final router = GoRouter.of(tester.element(find.text('No clusters yet')));
    unawaited(router.push<void>('/entries/entry-1/thoughts'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Pending'), findsOneWidget);
    expect(api.count('GET /entries/entry-1/thoughts'), 1);
    _expectInsightReads(api, 1);

    write.complete({..._thought, 'review_status': 'accepted'});
    await tester.pumpAndSettle();
    expect(find.textContaining('Accepted'), findsOneWidget);
    expect(find.textContaining('Pending'), findsNothing);
    expect(api.count('PATCH /thoughts/thought-1'), 1);
    _expectInsightReads(api, 2);
    await _checkInsights(tester, hasCluster: true);
    _expectInsightReads(api, 2);
  });

  testWidgets('a late review from Ada cannot refresh insights for Ben', (
    tester,
  ) async {
    final api = ControlledApi();
    final write = Completer<Object?>();
    _serveInsights(api, hasCluster: () => false);
    await _leaveDuringThoughtWrite(tester, api, write, deleting: false);

    await tester.pageBack();
    await tester.pumpAndSettle();
    api.responses['POST /auth/logout'] = (_) => null;
    await _tap(tester, find.byTooltip('Show menu'));
    await _tap(tester, find.text('Sign out'));
    expect(api.store.saved, isNull);
    expect(api.count('POST /auth/logout'), 1);
    _expectInsightReads(api, 1);
    _serveInsights(api, hasCluster: () => true);
    api.responses['POST /auth/login'] = (request) {
      expect(jsonDecode(request.data as String)['email'], 'ben@example.test');
      return _tokens('ben');
    };
    await _login(tester, email: 'ben@example.test');
    expect(api.store.saved?.accessToken, 'access-ben');
    _expectGraph(tester, hasCluster: true);
    final router = GoRouter.of(tester.element(find.byType(GraphCanvas)));
    unawaited(router.push<void>('/clusters'));
    await tester.pumpAndSettle();
    _expectClusters(hasCluster: true);
    _expectInsightReads(api, 2);

    expect(write.isCompleted, isFalse);
    write.complete({..._thought, 'review_status': 'accepted'});
    await tester.pumpAndSettle();
    expect(api.store.saved?.accessToken, 'access-ben');
    _expectInsightReads(api, 2);
    _expectClusters(hasCluster: true);
    await tester.pageBack();
    await tester.pumpAndSettle();
    _expectGraph(tester, hasCluster: true);
    _expectInsightReads(api, 2);
  });

  testWidgets(
    'search opens the matching entry and confirmed reviews refresh related views',
    (tester) async {
      final api = ControlledApi();
      var accepted = false;
      var failWrite = true;
      _serveInsights(api, hasCluster: () => accepted);
      api.responses.addAll({
        'POST /auth/login': (_) => _tokens('ada'),
        'POST /search': (request) {
          expect(jsonDecode(request.data as String), {
            'query': 'herbs',
            'mode': 'hybrid',
            'limit': 20,
          });
          return [
            {'thought': _thought, 'similarity': 0.9},
          ];
        },
        'GET /entries/entry-1': (_) => {..._entry, 'status': 'processed'},
        'GET /entries/entry-1/thoughts': (_) => [_thought],
        'PATCH /thoughts/thought-1': (request) {
          expect(jsonDecode(request.data as String), {
            'review_status': 'accepted',
          });
          if (failWrite) return ResponseBody.fromString('', 400);
          accepted = true;
          return {..._thought, 'review_status': 'accepted'};
        },
      });
      await _openWithInsights(
        tester,
        api,
        '/thoughts/search',
        hasCluster: false,
      );
      await tester.enterText(find.byType(TextField), 'herbs');
      await _tap(tester, find.text('Search'));
      await _tap(tester, find.widgetWithText(ListTile, 'Grow herbs'));

      Future<void> review() async {
        await _tap(tester, find.text('Review'));
        await _tap(tester, find.text('Accepted'));
      }

      await review();
      _expectInsightReads(api, 1);
      failWrite = false;
      await review();
      expect(api.count('PATCH /thoughts/thought-1'), 2);
      _expectInsightReads(api, 2);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await _checkInsights(tester, hasCluster: true);
      _expectInsightReads(api, 2);
    },
  );

  testWidgets(
    'graph opens thought and cluster details and refreshes after a confirmed edit',
    (tester) async {
      final api = ControlledApi();
      var title = 'Gardening';
      var reject = true;
      api.responses.addAll({
        'POST /auth/login': (_) => _tokens('ada'),
        'GET /graph': (_) => {
          'nodes': [
            {
              ..._thought,
              'type': 'thought',
              'cluster_ids': ['cluster-1'],
              'pinned': false,
              'position': {'x': -100, 'y': 0},
            },
            {
              ..._cluster,
              'title': title,
              'content': '',
              'type': 'cluster',
              'pinned': false,
              'position': {'x': 100, 'y': 0},
            },
          ],
          'edges': [],
        },
        'GET /thoughts/thought-1/relations': (_) => [],
        'GET /thoughts/thought-1': (_) => _thought,
        'GET /clusters': (_) => [
          {..._cluster, 'title': title},
        ],
        'GET /clusters/cluster-1': (_) => {..._cluster, 'title': title},
        'GET /clusters/cluster-1/thoughts': (_) => [
          {
            ..._thought,
            'cluster_id': 'cluster-1',
            'thought_id': 'thought-1',
            'relevance': 0.9,
          },
        ],
        'PATCH /clusters/cluster-1': (request) {
          if (reject) return ResponseBody.fromString('', 400);
          title = jsonDecode(request.data as String)['title'] as String;
          return {..._cluster, 'title': title};
        },
      });
      await api.mount(tester);
      api.responses['GET /entries'] = (_) => [];
      await _login(tester);
      final canvas = find.byType(GraphCanvas);
      final graph = tester.widget<GraphCanvas>(canvas);
      final viewport = GraphViewport.fit(
        graph.snapshot,
        tester.getSize(canvas),
      );
      await tester.tapAt(
        tester.getTopLeft(canvas) + viewport.screen(const Offset(-100, 0)),
      );
      await tester.pumpAndSettle();
      await _tap(tester, find.text('Open thought'));
      expect(find.text('Grow herbs'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await _tap(tester, find.widgetWithText(ActionChip, 'Gardening'));
      await _tap(tester, find.text('Open cluster'));
      await _tap(tester, find.text('Grow herbs'));
      expect(find.text('Thought'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      Future<void> edit() async {
        await _tap(tester, find.text('Edit cluster'));
        await tester.enterText(find.byType(TextField).first, 'Kitchen garden');
        await _tap(tester, find.text('Save'));
      }

      await edit();
      expect(find.text('The cluster change was rejected.'), findsOneWidget);
      expect(api.count('GET /graph'), 1);
      reject = false;
      await edit();
      expect(api.count('GET /graph'), 2);
      expect(find.text('Kitchen garden'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      final snapshot = tester.widget<GraphCanvas>(canvas).snapshot;
      expect(snapshot.graph.nodes['cluster-1']!.title, 'Kitchen garden');
    },
  );

  testWidgets('password change and deletion end the account session', (
    tester,
  ) async {
    final api = ControlledApi();
    api.responses.addAll({
      'POST /auth/login': (_) => _tokens('ada'),
      'GET /users/me': (_) => {
        ..._dates,
        'id': 'user-1',
        'username': 'Ada',
        'email': 'ada@example.test',
      },
      'GET /users/me/settings': (_) => {
        ..._dates,
        'user_id': 'user-1',
        'language': 'en',
        'timezone': 'UTC',
      },
      'PUT /users/me/password': (request) {
        expect(jsonDecode(request.data as String), {
          'current_password': 'password',
          'new_password': 'new-password',
        });
        return null;
      },
      'DELETE /users/me': (_) => null,
    });
    final container = await api.mount(tester);
    container.read(routerProvider).go('/profile');
    await tester.pumpAndSettle();
    await _login(tester);
    expect(find.text('Ada'), findsOneWidget);
    final fields = find.byType(TextFormField);
    await tester.ensureVisible(fields.at(4));
    await tester.pumpAndSettle();
    await tester.enterText(fields.at(4), 'password');
    await tester.enterText(fields.at(5), 'new-password');
    await _tap(tester, find.text('Change password'));
    expect(api.store.saved, isNull);
    expect(find.text('Ada'), findsNothing);
    expect(find.widgetWithText(FilledButton, 'Sign in'), findsOneWidget);
    await _login(tester);
    expect(api.count('GET /users/me'), 2);
    await _tap(tester, find.text('Delete account'));
    await _tap(tester, find.widgetWithText(FilledButton, 'Delete account'));
    expect(api.count('DELETE /users/me'), 1);
    expect(container.read(sessionControllerProvider).sessionId, isNull);
    expect(api.store.saved, isNull);
    expect(find.text('Ada'), findsNothing);
  });
}
