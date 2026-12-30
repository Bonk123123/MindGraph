import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mindgraph/app/di/mind_map_providers.dart';
import 'package:mindgraph/core/errors/failure.dart';
import 'package:mindgraph/core/network/dio_client.dart';
import 'package:mindgraph/features/mind_map/presentation/graph_canvas.dart';
import 'package:mindgraph/features/mind_map/presentation/graph_viewport.dart';
import 'package:mindgraph/features/mind_map/presentation/mind_map_page.dart';

import 'fixtures.dart';

Future<void> openFirstThought(WidgetTester tester, GraphApi api) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        graphRepositoryProvider.overrideWith((ref) => api.repository),
      ],
      child: const MaterialApp(
        home: TickerMode(enabled: false, child: MindMapPage()),
      ),
    ),
  );
  await tester.pumpAndSettle();
  final canvas = find.byType(GraphCanvas);
  final snapshot = tester.widget<GraphCanvas>(canvas).snapshot;
  final view = GraphViewport.fit(snapshot, tester.getSize(canvas));
  final position = snapshot.placements['a']!;
  await tester.tapAt(
    tester.getTopLeft(canvas) + view.screen(Offset(position.x, position.y)),
  );
  await tester.pumpAndSettle();
  expect(find.text('First'), findsOneWidget);
  api.requests.clear();
}

void main() {
  testWidgets('unpin waits for the server layout and preserves other pins', (
    tester,
  ) async {
    final api = GraphApi();
    final pending = Completer<Object?>();
    api.respond = (request) async {
      if (request.method == HttpMethod.put) return pending.future;
      if (request.path == '/graph') return graphJson(pinned: true, x: -60);
      return [relationJson()];
    };
    await openFirstThought(tester, api);
    await tester.tap(find.text('Unpin'));
    await tester.pump();
    expect(api.requests.single.body, {
      'positions': [
        {'id': 'a', 'pinned': false},
      ],
    });
    final canvas = find.byType(GraphCanvas);
    expect(tester.widget<GraphCanvas>(canvas).enabled, isFalse);
    expect(find.text('Unpin'), findsOneWidget);
    pending.complete(graphJson(x: -120));
    await tester.pumpAndSettle();
    final updated = tester.widget<GraphCanvas>(canvas);
    expect(updated.enabled, isTrue);
    expect(updated.selectedId, 'a');
    expect(updated.snapshot.placements['a']!.x, -120);
    expect(updated.snapshot.placements['a']!.pinned, isFalse);
    expect(updated.snapshot.placements['b']!.pinned, isTrue);
    expect(find.text('Unpin'), findsNothing);
  });

  testWidgets('editing validates similarity and refreshes the displayed value', (
    tester,
  ) async {
    final api = GraphApi();
    var similarity = -0.5;
    api.respond = (request) async {
      if (request.method == HttpMethod.patch) {
        similarity = request.body!['similarity']! as double;
        return relationJson(similarity: similarity);
      }
      if (request.path == '/graph') return graphJson(weight: similarity);
      return [relationJson(similarity: similarity)];
    };
    await openFirstThought(tester, api);
    await tester.tap(find.byTooltip('Edit relation'));
    await tester.pumpAndSettle();
    final field = find.byType(TextFormField);
    await tester.enterText(field, '1.01');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(api.requests, isEmpty);

    await tester.enterText(field, '0,75');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(api.requests.map((r) => r.path), [
      '/relations/r',
      '/graph',
      '/thoughts/a/relations',
    ]);
    expect(api.requests.first.body, {'similarity': 0.75});
    expect(find.text('Similarity 0.75'), findsOneWidget);
    expect(find.text('Similarity -0.5'), findsNothing);
  });

  testWidgets('a duplicate relation shows the conflict in the selected thought', (
    tester,
  ) async {
    final api = GraphApi();
    api.respond = (request) async {
      if (request.method == HttpMethod.post) throw Failure.conflict;
      if (request.path == '/graph') return graphJson();
      return [relationJson()];
    };
    await openFirstThought(tester, api);
    await tester.tap(find.byTooltip('Add relation'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    final choices = find.byType(DropdownMenuItem<String>);
    expect(find.descendant(of: choices, matching: find.text('First')), findsNothing);
    expect(find.descendant(of: choices, matching: find.text('Group')), findsNothing);
    await tester.tap(find.descendant(of: choices, matching: find.text('Second')).last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '-1');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(api.requests.single.body, {
      'source_id': 'a',
      'target_id': 'b',
      'similarity': -1.0,
    });
    expect(find.textContaining('already exists'), findsOneWidget);
    expect(find.text('Similarity -0.5'), findsOneWidget);
    expect(find.text('First'), findsOneWidget);
  });
}
