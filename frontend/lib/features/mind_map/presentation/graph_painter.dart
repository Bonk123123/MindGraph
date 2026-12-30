import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../domain/graph.dart';
import 'graph_viewport.dart';

const _palette = [
  Color(0xffb49aff),
  Color(0xff6ddfc8),
  Color(0xff78b6ff),
  Color(0xffffae83),
  Color(0xffff8fbe),
  Color(0xff71dbff),
  Color(0xffffd477),
  Color(0xffa7e98b),
  Color(0xffdf9bff),
  Color(0xffff8e8b),
];

/// A cluster and its members share a hue. Use a stable ID instead of the
/// drawing order so a refresh or a new thought cannot recolor the map.
Color graphNodeColor(GraphNode node) {
  final id = node.clusterIds.isEmpty ? node.id : node.clusterIds.first;
  var hash = 0;
  for (final unit in id.codeUnits) {
    hash = (hash * 31 + unit) & 0x7fffffff;
  }
  return _palette[hash % _palette.length];
}

class MapBackground extends CustomPainter {
  const MapBackground();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xff08090b),
    );
    final dots = <Offset>[];
    for (double x = 12; x < size.width; x += 24) {
      for (double y = 12; y < size.height; y += 24) {
        dots.add(Offset(x, y));
      }
    }
    canvas.drawPoints(
      ui.PointMode.points,
      dots,
      Paint()
        ..color = const Color(0xff22242b)
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 1.6,
    );
  }

  @override
  bool shouldRepaint(MapBackground oldDelegate) => false;
}

class EmptyConstellation extends CustomPainter {
  const EmptyConstellation();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(math.min(size.width / 240, size.height / 144));
    const points = [
      Offset(0, 0),
      Offset(-68, -26),
      Offset(-92, 16),
      Offset(-39, 42),
      Offset(48, -39),
      Offset(88, -14),
      Offset(70, 30),
      Offset(28, 55),
    ];
    const connections = [
      (0, 1),
      (1, 2),
      (2, 3),
      (3, 0),
      (0, 4),
      (4, 5),
      (5, 6),
      (6, 0),
      (6, 7),
    ];
    for (final (a, b) in connections) {
      canvas.drawLine(
        points[a],
        points[b],
        Paint()..color = const Color(0xff464255),
      );
    }
    const colors = [0, 1, 1, 2, 2, 2, 3, 3];
    for (var i = 0; i < points.length; i++) {
      _drawStar(
        canvas,
        points[i],
        _palette[colors[i]],
        i == 0 ? 18 : 5,
        cluster: i == 0,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(EmptyConstellation oldDelegate) => false;
}

void _drawStar(
  Canvas canvas,
  Offset center,
  Color color,
  double radius, {
  required bool cluster,
  double selection = 0,
  double wave = 0,
  double opacity = 1,
}) {
  final glow = radius * (cluster ? 3.8 : 5.2) * (1 + wave * 0.24);
  canvas.drawCircle(
    center,
    glow,
    Paint()
      ..shader = ui.Gradient.radial(
        center,
        glow,
        [
          color.withValues(
            alpha: (0.55 + selection * 0.15 + wave * 0.2) * opacity,
          ),
          color.withValues(alpha: (0.22 + wave * 0.09) * opacity),
          color.withValues(alpha: 0),
        ],
        const [0, 0.35, 1],
      ),
  );
  final ring = Paint()..style = PaintingStyle.stroke;
  if (cluster) {
    canvas.drawCircle(
      center,
      radius,
      Paint()..color = const Color(0xff0e1016).withValues(alpha: opacity),
    );
    canvas.drawCircle(
      center,
      radius,
      ring..color = color.withValues(alpha: opacity),
    );
    canvas.drawCircle(
      center,
      radius * (1.4 + wave * 0.15),
      ring..color = color.withValues(alpha: (0.45 + wave * 0.22) * opacity),
    );
  }
  final core = radius * (cluster ? 0.5 : 1.0) * (1 + wave * 0.16);
  canvas.drawCircle(
    center,
    core,
    Paint()..color = color.withValues(alpha: opacity),
  );
  canvas.drawCircle(
    center,
    core * 0.4,
    Paint()
      ..color = Color.lerp(
        color,
        Colors.white,
        0.68,
      )!.withValues(alpha: opacity),
  );
  if (selection > 0) {
    canvas.drawCircle(
      center,
      radius + 6 + selection * 4,
      ring
        ..color = Colors.white.withValues(alpha: selection * opacity)
        ..strokeWidth = 1.5,
    );
  }
}

class GraphPainter extends CustomPainter {
  GraphPainter({
    required this.snapshot,
    required this.view,
    required this.selectedId,
    required this.dragged,
    required this.preview,
    required this.direction,
    required this.textScaler,
    required this.labelStyle,
    required this.controls,
    required this.canvasSize,
    required this.pulse,
    required this.entering,
    required this.reveal,
    required this.previousId,
    required this.selection,
  }) : super(repaint: Listenable.merge([pulse, reveal, selection]));

  final GraphSnapshot snapshot;
  final GraphViewport view;
  final String? selectedId;
  final String? dragged;
  final Offset? preview;
  final TextDirection direction;
  final TextScaler textScaler;
  final TextStyle labelStyle;
  final Rect controls;
  final Size canvasSize;
  final Animation<double>? pulse;
  final Set<String> entering;
  final Animation<double> reveal;
  final String? previousId;
  final Animation<double> selection;

  late final _centers = <String, Offset>{
    for (final entry in snapshot.placements.entries)
      entry.key: view.screen(
        entry.key == dragged && preview != null
            ? preview!
            : Offset(entry.value.x, entry.value.y),
      ),
  };
  late final _colors = <String, Color>{
    for (final node in snapshot.graph.nodes.values)
      node.id: graphNodeColor(node),
  };
  Set<String> _adjacent(String? id) => {
    for (final edge in snapshot.graph.edges)
      if (id == edge.sourceId || id == edge.targetId) ...[
        edge.sourceId,
        edge.targetId,
      ],
  };
  late final _neighbors = _adjacent(selectedId);
  late final _previousNeighbors = _adjacent(previousId);
  late final _visible = _visibleNodes();

  List<_VisualNode> _visibleNodes() {
    final visible = <_VisualNode>[];
    final padded = (Offset.zero & canvasSize).inflate(42);
    for (final node in snapshot.graph.nodes.values) {
      final center = _centers[node.id]!;
      if (!padded.contains(center)) continue;
      final cluster = node.type == NodeType.cluster;
      final importance = node.importance.clamp(0.0, 1.0).toDouble();
      final radius = cluster
          ? (view.scale * 15).clamp(6.0, 24.0).toDouble()
          : (view.scale * (5 + importance * 4)).clamp(3.0, 13.0).toDouble();
      visible.add(
        _VisualNode(
          node: node,
          center: center,
          radius: radius,
          color: _colors[node.id]!,
          selected: node.id == selectedId,
          neighbor: _neighbors.contains(node.id),
          pinned: snapshot.placements[node.id]!.pinned,
        ),
      );
    }
    visible.sort((a, b) => b.priority.compareTo(a.priority));
    return visible;
  }

  // Stagger the peaks so the whole map never flashes in unison.
  double _phase(String id) => (pulse?.value ?? 0) + (id.hashCode % 360) / 360;

  double _wave(String id) =>
      pulse == null ? 0 : math.sin(2 * math.pi * _phase(id));

  double _arrival(String id) {
    if (reveal.isCompleted || !entering.contains(id)) return 1;
    final delay = (id.hashCode % 100) / 100 * 0.36;
    return Curves.easeOutCubic.transform(
      ((reveal.value - delay) / (1 - delay)).clamp(0.0, 1.0),
    );
  }

  double _focus(String id, String? selected, Set<String> neighbors) =>
      selected == null || id == selected || neighbors.contains(id) ? 1 : 0;

  Offset _position(String id) {
    final center = _centers[id]!;
    if (pulse == null || id == dragged || snapshot.placements[id]!.pinned) {
      return center;
    }
    final angle = 2 * math.pi * _phase(id);
    final drift = snapshot.graph.nodes[id]?.type == NodeType.cluster
        ? 3.0
        : 5.0;
    return center +
        Offset(math.cos(angle) * drift, math.sin(angle) * drift * 0.75);
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    final progress = Curves.easeOutCubic.transform(selection.value);
    final positions = <String, Offset>{
      for (final id in _centers.keys) id: _position(id),
    };
    for (final edge in snapshot.graph.edges) {
      final start = positions[edge.sourceId];
      final end = positions[edge.targetId];
      if (start == null || end == null || !start.isFinite || !end.isFinite) {
        continue;
      }
      final active = selectedId == edge.sourceId || selectedId == edge.targetId;
      final wasActive =
          previousId == edge.sourceId || previousId == edge.targetId;
      final membership = edge.type == EdgeType.membership;
      final strength = edge.weight.abs().clamp(0.0, 1.0).toDouble();
      final arrival = math.min(
        _arrival(edge.sourceId),
        _arrival(edge.targetId),
      );
      if (arrival == 0) continue;
      final normal = membership ? 0.55 : 0.4;
      final before = wasActive
          ? 0.95
          : previousId == null
          ? normal
          : 0.12;
      final after = active
          ? 0.95
          : selectedId == null
          ? normal
          : 0.12;
      final opacity = ui.lerpDouble(before, after, progress)! * arrival;
      final amplitude = math.min(0.24, 1 / opacity - 1);
      final source = _colors[edge.sourceId]!.withValues(
        alpha: opacity * (1 + amplitude * _wave(edge.sourceId)),
      );
      final target = _colors[edge.targetId]!.withValues(
        alpha: opacity * (1 + amplitude * _wave(edge.targetId)),
      );
      final line = Paint()
        ..color = source
        ..strokeWidth =
            ui.lerpDouble(
              wasActive ? 1.5 : 0.8,
              active ? 1.5 : 0.8,
              progress,
            )! +
            strength;
      if (source != target && start != end) {
        line.shader = ui.Gradient.linear(start, end, [source, target]);
      }
      canvas.drawLine(start, end, line);
      if (pulse != null && opacity > 0.15 && start != end) {
        final t = _phase(edge.id) % 1;
        final light = Offset.lerp(start, end, t)!;
        final tint = Color.lerp(source, target, t)!;
        final brightness = math.sin(math.pi * t) * opacity;
        final spark = Color.lerp(tint, Colors.white, 0.45)!;
        canvas.drawCircle(
          light,
          7,
          Paint()
            ..shader = ui.Gradient.radial(light, 7, [
              spark.withValues(alpha: brightness * 0.4),
              tint.withValues(alpha: 0),
            ]),
        );
        canvas.drawCircle(
          light,
          2.2,
          Paint()..color = spark.withValues(alpha: brightness),
        );
      }
    }

    for (final item in _visible.reversed) {
      final id = item.node.id;
      final arrival = _arrival(id);
      if (arrival == 0) continue;
      final focus = ui.lerpDouble(
        _focus(id, previousId, _previousNeighbors),
        _focus(id, selectedId, _neighbors),
        progress,
      )!;
      final highlight = ui.lerpDouble(
        id == previousId ? 1 : 0,
        item.selected ? 1 : 0,
        progress,
      )!;
      final center = positions[id]!;
      _drawStar(
        canvas,
        center,
        Color.lerp(item.color, const Color(0xff08090b), 0.52 * (1 - focus))!,
        item.radius * (0.65 + 0.35 * arrival) * (1 + highlight * 0.2),
        cluster: item.cluster,
        selection: highlight,
        wave: id == dragged ? 0 : _wave(id) * focus,
        opacity: arrival,
      );
      if (item.pinned) {
        final point = center + Offset(item.extent * 0.7, -item.extent * 0.7);
        canvas.drawCircle(point, 3.8, Paint()..color = const Color(0xff08090b));
        canvas.drawCircle(
          point,
          2.3,
          Paint()..color = Colors.white.withValues(alpha: arrival),
        );
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(GraphPainter oldDelegate) =>
      oldDelegate.snapshot != snapshot ||
      oldDelegate.view != view ||
      oldDelegate.selectedId != selectedId ||
      oldDelegate.dragged != dragged ||
      oldDelegate.preview != preview ||
      oldDelegate.direction != direction ||
      oldDelegate.textScaler != textScaler ||
      oldDelegate.labelStyle != labelStyle ||
      oldDelegate.controls != controls ||
      oldDelegate.canvasSize != canvasSize ||
      oldDelegate.previousId != previousId ||
      oldDelegate.entering != entering ||
      oldDelegate.pulse != pulse;
}

/// Keep text layout and collision checks outside the animation's repaint loop.
class GraphLabelsPainter extends CustomPainter {
  GraphLabelsPainter(this.graph) : super(repaint: graph.reveal);

  final GraphPainter graph;

  @override
  void paint(Canvas canvas, Size size) {
    final labels = _LabelSpace(Offset.zero & size)..reserve(graph.controls);
    for (final item in graph._visible) {
      labels.reserve(Rect.fromCircle(center: item.center, radius: item.extent));
    }
    for (final item in graph._visible.take(160)) {
      if (item.selected ||
          item.cluster ||
          item.neighbor ||
          graph.view.scale >= 0.45) {
        _drawLabel(canvas, labels, item);
      }
    }
  }

  void _drawLabel(Canvas canvas, _LabelSpace space, _VisualNode item) {
    final arrival = graph._arrival(item.node.id);
    if (arrival == 0) return;
    final prominent = item.cluster || item.selected;
    final title = TextPainter(
      text: TextSpan(
        text: item.node.title,
        style: graph.labelStyle.copyWith(
          color:
              (prominent
                      ? item.color
                      : Color.lerp(item.color, Colors.white, 0.62)!)
                  .withValues(alpha: arrival),
          fontSize: prominent ? 14 : 13,
          fontWeight: prominent ? FontWeight.w600 : FontWeight.w400,
        ),
      ),
      textDirection: graph.direction,
      textScaler: graph.textScaler,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: math.min(180.0, space.bounds.width * 0.68));
    final box = space.place(item, Size(title.width + 16, title.height + 8));
    if (box != null) {
      final background = RRect.fromRectAndRadius(box, const Radius.circular(8));
      canvas.drawRRect(
        background,
        Paint()
          ..color = const Color(0xff0e1015).withValues(alpha: 0.95 * arrival),
      );
      if (prominent) {
        canvas.drawRRect(
          background,
          Paint()
            ..style = PaintingStyle.stroke
            ..color = item.color.withValues(alpha: 0.35 * arrival),
        );
      }
      title.paint(canvas, box.topLeft + const Offset(8, 4));
    }
    title.dispose();
  }

  @override
  bool shouldRepaint(GraphLabelsPainter oldDelegate) =>
      graph.shouldRepaint(oldDelegate.graph);
}

class _VisualNode {
  const _VisualNode({
    required this.node,
    required this.center,
    required this.radius,
    required this.color,
    required this.selected,
    required this.neighbor,
    required this.pinned,
  });

  final GraphNode node;
  final Offset center;
  final double radius;
  final Color color;
  final bool selected;
  final bool neighbor;
  final bool pinned;

  bool get cluster => node.type == NodeType.cluster;
  double get extent => math.max(
    cluster ? radius * 1.55 : radius + 2,
    selected ? radius * 1.2 + 10 : 0.0,
  );
  double get priority =>
      (selected ? 8.0 : 0.0) +
      (cluster ? 4 : 0) +
      (neighbor ? 2 : 0) +
      node.importance.clamp(0.0, 1.0).toDouble();
}

/// Index occupied screen space locally so a crowded map does not require
/// testing every label against every other node.
class _LabelSpace {
  _LabelSpace(this.bounds);

  final Rect bounds;
  final _cells = <(int, int), List<Rect>>{};

  Iterable<(int, int)> _keys(Rect rect) sync* {
    const side = 48;
    for (var x = rect.left ~/ side; x <= rect.right ~/ side; x++) {
      for (var y = rect.top ~/ side; y <= rect.bottom ~/ side; y++) {
        yield (x, y);
      }
    }
  }

  void reserve(Rect rect) {
    for (final key in _keys(rect)) {
      (_cells[key] ??= []).add(rect);
    }
  }

  Rect? place(_VisualNode item, Size size) {
    final distance = item.extent + 6;
    final horizontal = distance + size.width / 2;
    final vertical = distance + size.height / 2;
    for (final delta in [
      Offset(0, vertical),
      Offset(0, -vertical),
      Offset(horizontal, 0),
      Offset(-horizontal, 0),
    ]) {
      final box = (Offset.zero & size).shift(
        item.center + delta - size.center(Offset.zero),
      );
      final padded = box.inflate(3);
      if (padded.left < 0 ||
          padded.top < 0 ||
          padded.right > bounds.right ||
          padded.bottom > bounds.bottom) {
        continue;
      }
      final blocked = _keys(
        padded,
      ).any((key) => _cells[key]?.any(padded.overlaps) ?? false);
      if (blocked) continue;
      reserve(padded);
      return box;
    }
    return null;
  }
}
