import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mindgraph/app/di/mind_map_providers.dart';
import 'package:mindgraph/core/errors/failure.dart';
import 'package:mindgraph/core/network/dio_client.dart';
import 'package:mindgraph/features/mind_map/presentation/graph_canvas.dart';
import 'package:mindgraph/features/mind_map/presentation/graph_painter.dart';
import 'package:mindgraph/features/mind_map/presentation/graph_viewport.dart';
import 'package:mindgraph/features/mind_map/presentation/mind_map_page.dart';

import 'fixtures.dart';

void main() {
  testWidgets('map pulses only while visible and motion is allowed', (
    tester,
  ) async {
    final snapshot = await GraphApi().repository.load();
    Widget map({bool visible = true, bool reduced = false, String? selected}) =>
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: reduced),
            child: TickerMode(
              enabled: visible,
              child: GraphCanvas(
                snapshot: snapshot,
                selectedId: selected,
                onSelect: (_) {},
                onMove: (_, _, _) => fail('Unexpected position change'),
                enabled: true,
                fitLabel: 'Fit graph',
              ),
            ),
          ),
        );
    GraphPainter painter() => tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((widget) => widget.painter)
        .whereType<GraphPainter>()
        .single;

    await tester.pumpWidget(map());
    final phase = painter().pulse!.value;
    expect(painter().reveal.value, 0);
    await tester.pump(const Duration(milliseconds: 300));
    expect(painter().reveal.value, inExclusiveRange(0, 1));
    await tester.pump(const Duration(seconds: 1));
    expect(painter().pulse!.value, isNot(phase));
    expect(painter().reveal.value, 1);
    await tester.pumpWidget(map(selected: 'a'));
    await tester.pump(const Duration(milliseconds: 120));
    expect(painter().selection.value, inExclusiveRange(0, 1));
    await tester.pumpWidget(map(visible: false));
    expect(painter().pulse, isNull);
    await tester.pumpWidget(map());
    expect(painter().pulse, isNotNull);
    expect(painter().reveal.value, 1);
    await tester.pumpWidget(map(reduced: true));
    expect(painter().pulse, isNull);
  });

  test('fit and focal zoom preserve negative server coordinates', () async {
    final snapshot = await GraphApi().repository.load();
    const size = Size(320, 240);
    final view = GraphViewport.fit(snapshot, size);
    const point = Offset(-100, 0);
    final screen = view.screen(point);
    expect(view.hitTest(snapshot, screen), 'a');
    expect(view.hitTest(snapshot, view.screen(const Offset(0, -100))), 'c');
    final moved = view.transform(screen, screen, view.scale * 2);
    expect((moved.world(screen) - point).distance, lessThan(0.0001));
    expect(moved.hitTest(snapshot, screen), 'a');
    expect(moved.hitTest(snapshot, Offset.zero), isNull);
  });

  test('fit and zoom keep distant pins visible on a narrow canvas', () async {
    final api = GraphApi();
    api.respond = (_) async =>
        graphJson(pinned: true, x: -500000, secondX: 500000);
    final snapshot = await api.repository.load();
    const size = Size(320, 240);
    final view = GraphViewport.fit(snapshot, size);
    const left = Offset(-500000, 0);
    const right = Offset(500000, 0);
    expect(view.screen(left).dx, closeTo(24, 0.1));
    expect(view.screen(right).dx, closeTo(296, 0.1));
    expect(view.hitTest(snapshot, view.screen(left)), 'a');
    expect(view.hitTest(snapshot, view.screen(right)), 'b');

    final center = size.center(Offset.zero);
    final zoomed = view.transform(center, center, view.scale / 2);
    expect(zoomed.scale, lessThan(view.scale));
    expect(zoomed.screen(left).dx, greaterThan(view.screen(left).dx));
    expect(zoomed.screen(right).dx, lessThan(view.screen(right).dx));
    const delta = Offset(10, 5);
    final panned = zoomed.transform(center, center + delta, zoomed.scale);
    expect(panned.screen(left), zoomed.screen(left) + delta);
    expect(panned.screen(right), zoomed.screen(right) + delta);
  });

  testWidgets('embedded map shows its prompt without a duplicate header', (
    tester,
  ) async {
    final api = GraphApi();
    api.respond = (_) async => {'nodes': [], 'edges': []};
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          graphRepositoryProvider.overrideWith((ref) => api.repository),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: MindMapPage(embedded: true, emptyMessage: 'Processing entry'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(AppBar), findsNothing);
    expect(find.text('No nodes yet'), findsOneWidget);
    expect(find.text('Processing entry'), findsOneWidget);
  });

  testWidgets('Fit graph restores both distant pins after zooming in', (
    tester,
  ) async {
    final api = GraphApi();
    api.respond = (_) async =>
        graphJson(pinned: true, x: -500000, secondX: 500000);
    final snapshot = await api.repository.load();
    final selections = <String?>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 320,
              height: 240,
              child: GraphCanvas(
                snapshot: snapshot,
                selectedId: null,
                onSelect: selections.add,
                onMove: (_, _, _) => fail('Unexpected position change'),
                enabled: true,
                fitLabel: 'Fit graph',
              ),
            ),
          ),
        ),
      ),
    );
    final center = tester.getCenter(find.byType(GraphCanvas));

    Future<void> zoom(double scrollDelta) async {
      await tester.sendEventToBinding(
        PointerScrollEvent(
          position: center,
          scrollDelta: Offset(0, scrollDelta),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 240));
    }

    // The fitted pins sit 24 pixels from the edges of the 320-pixel canvas.
    const fitted = Offset(136, 0);
    await tester.tap(find.byTooltip('Zoom out'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final scale = tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((widget) => widget.painter)
        .whereType<GraphPainter>()
        .single
        .view
        .scale;
    final initial = GraphViewport.fit(snapshot, const Size(320, 240)).scale;
    expect(scale, inExclusiveRange(initial / 1.3, initial));
    await tester.pump(const Duration(milliseconds: 140));
    await tester.tapAt(center - fitted / 1.3);
    expect(selections, ['a']);
    await tester.tap(find.byTooltip('Zoom in'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 240));
    await tester.tapAt(center - fitted);
    expect(selections, ['a', 'a']);
    selections.clear();

    await zoom(-300 * math.ln2);
    await tester.tapAt(center - fitted);
    expect(selections, [null]);

    await tester.tap(find.byTooltip('Fit graph'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 240));
    await tester.tapAt(center - fitted);
    await tester.tapAt(center + fitted);
    expect(selections, [null, 'a', 'b']);

    await zoom(300 * math.ln2);
    await tester.tapAt(center - fitted / 2);
    await tester.tapAt(center + fitted / 2);
    expect(selections, [null, 'a', 'b', 'a', 'b']);
  });

  testWidgets('pan, zoom and fit do not write positions', (tester) async {
    final api = GraphApi();
    final snapshot = await api.repository.load();
    String? selected;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GraphCanvas(
            snapshot: snapshot,
            selectedId: null,
            onSelect: (id) => selected = id,
            onMove: (_, _, _) => fail('Unexpected position change'),
            enabled: true,
            fitLabel: 'Fit graph',
          ),
        ),
      ),
    );
    final canvas = find.byType(GraphCanvas);
    final view = GraphViewport.fit(snapshot, tester.getSize(canvas));
    final center = view.screen(const Offset(-100, 0));
    const delta = Offset(60, 40);
    await tester.dragFrom(const Offset(100, 100), delta);
    await tester.pump();
    await tester.tapAt(center + delta);
    expect(selected, 'a');
    selected = null;
    await tester.sendEventToBinding(
      PointerScrollEvent(
        position: center + delta,
        scrollDelta: const Offset(0, -150),
      ),
    );
    await tester.pump();
    await tester.tap(find.byTooltip('Fit graph'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 240));
    await tester.tapAt(center);
    expect(selected, 'a');
  });

  testWidgets('a drag after zoom reports the node center in server units', (
    tester,
  ) async {
    final snapshot = await GraphApi().repository.load();
    final moves = <(String, double, double)>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GraphCanvas(
            snapshot: snapshot,
            selectedId: null,
            onSelect: (_) {},
            onMove: (id, x, y) => moves.add((id, x, y)),
            enabled: true,
            fitLabel: 'Fit graph',
          ),
        ),
      ),
    );
    final canvas = find.byType(GraphCanvas);
    final view = GraphViewport.fit(snapshot, tester.getSize(canvas));
    final center =
        tester.getTopLeft(canvas) + view.screen(const Offset(-100, 0));
    await tester.sendEventToBinding(
      PointerScrollEvent(
        position: center,
        scrollDelta: Offset(0, -300 * math.ln2),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 240));
    final gesture = await tester.startGesture(center + const Offset(8, 4));
    await gesture.moveBy(const Offset(60, -30));
    await tester.pump();
    expect(moves, isEmpty);
    await gesture.up();
    await tester.pump();
    final (id, x, y) = moves.single;
    expect(id, 'a');
    expect(x, closeTo(-100 + 60 / (view.scale * 2), 0.0001));
    expect(y, closeTo(-30 / (view.scale * 2), 0.0001));
  });

  testWidgets('cancelled drags and two-finger zoom never pin a node', (
    tester,
  ) async {
    final snapshot = await GraphApi().repository.load();
    final moves = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GraphCanvas(
            snapshot: snapshot,
            selectedId: null,
            onSelect: (_) {},
            onMove: (id, x, y) => moves.add(id),
            enabled: true,
            fitLabel: 'Fit graph',
          ),
        ),
      ),
    );
    final view = GraphViewport.fit(
      snapshot,
      tester.getSize(find.byType(GraphCanvas)),
    );
    final center = view.screen(const Offset(-100, 0));
    final cancelled = await tester.startGesture(center);
    await cancelled.moveBy(const Offset(60, 0));
    await cancelled.cancel();
    await tester.pump();
    final first = await tester.startGesture(center);
    await first.moveBy(const Offset(60, 0));
    final second = await tester.startGesture(center + const Offset(120, 0));
    await second.moveBy(const Offset(70, 0));
    await second.up();
    await first.moveBy(const Offset(-40, 0));
    await first.up();
    await tester.pump();
    expect(moves, isEmpty);
  });

  testWidgets('failed drag restores the server position and shows the error', (
    tester,
  ) async {
    final api = GraphApi();
    api.respond = (request) async {
      if (request.method == HttpMethod.put) throw Failure.invalidRequest;
      if (request.path == '/graph') return graphJson();
      return [relationJson()];
    };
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
    final center =
        tester.getTopLeft(canvas) + view.screen(const Offset(-100, 0));
    await tester.dragFrom(center, const Offset(70, 30));
    await tester.pumpAndSettle();
    expect(api.requests.last.method, HttpMethod.put);
    expect(find.text('Invalid change'), findsOneWidget);
    expect(tester.widget<GraphCanvas>(canvas).snapshot, same(snapshot));
    final restored =
        tester.getTopLeft(canvas) +
        GraphViewport.fit(
          snapshot,
          tester.getSize(canvas),
        ).screen(const Offset(-100, 0));
    await tester.tapAt(restored);
    await tester.pumpAndSettle();
    expect(find.text('Details'), findsOneWidget);
    expect(find.text('Second'), findsOneWidget);
    expect(find.text('Unpin'), findsNothing);
  });
}
