import 'dart:math' as math;
import 'dart:ui';

import '../domain/graph.dart';

final class GraphViewport {
  const GraphViewport(this.scale, this.origin, {this.minScale = 0.001});

  final double scale;
  final Offset origin;
  final double minScale;

  static double radius(GraphNode node) =>
      node.type == NodeType.cluster ? 28 : 21;

  factory GraphViewport.fit(GraphSnapshot snapshot, Size size) {
    Rect? bounds;
    for (final node in snapshot.graph.nodes.values) {
      final position = snapshot.placements[node.id]!;
      final box = Rect.fromCircle(
        center: Offset(position.x, position.y),
        radius: radius(node),
      );
      bounds = bounds?.expandToInclude(box) ?? box;
    }
    if (bounds == null || size.isEmpty) {
      return GraphViewport(1, size.center(Offset.zero));
    }
    // Halve the endpoints before subtracting to avoid overflowing a wide span.
    final start = bounds.topLeft / 2;
    final end = bounds.bottomRight / 2;
    final halfSpan = end - start;
    final scale = math
        .min(
          math.max(0.5, size.width / 2 - 24) / halfSpan.dx,
          math.max(0.5, size.height / 2 - 24) / halfSpan.dy,
        )
        .clamp(double.minPositive, 1.5)
        .toDouble();
    return GraphViewport(
      scale,
      size.center(Offset.zero) - (start + end) * scale,
      // Keep room to zoom out even when fitting requires a very small scale.
      minScale: math.min(0.001, scale / 2),
    );
  }

  Offset screen(Offset point) => origin + point * scale;
  Offset world(Offset point) => (point - origin) / scale;

  GraphViewport lerp(GraphViewport end, double t) => GraphViewport(
    scale * (1 - t) + end.scale * t,
    Offset.lerp(origin, end.origin, t)!,
    minScale: end.minScale,
  );

  GraphViewport transform(Offset from, Offset to, double newScale) {
    final next = newScale.clamp(minScale, 6.0).toDouble();
    final focalOffset = (from - origin) * (next / scale);
    return GraphViewport(next, to - focalOffset, minScale: minScale);
  }

  String? hitTest(GraphSnapshot snapshot, Offset point) {
    String? hit;
    double nearest = double.infinity;
    for (final node in snapshot.graph.nodes.values) {
      final position = snapshot.placements[node.id]!;
      final center = screen(Offset(position.x, position.y));
      final distance = (point - center).distance;
      if (distance <= math.max(12, radius(node) * scale) &&
          distance < nearest) {
        hit = node.id;
        nearest = distance;
      }
    }
    return hit;
  }
}
