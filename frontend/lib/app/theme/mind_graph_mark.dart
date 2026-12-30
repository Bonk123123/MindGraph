import 'dart:ui' as ui;

import 'package:flutter/material.dart';

class MindGraphMark extends StatelessWidget {
  const MindGraphMark({this.size = 32, super.key});

  final double size;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: const _MarkPainter());
}

const _violet = Color(0xFFB49AFF);
const _mint = Color(0xFF6DDFC8);
const _blue = Color(0xFF78B6FF);
const _peach = Color(0xFFFFAE83);

void _node(Canvas canvas, Offset point, double radius, Color color) {
  final halo = Paint()
    ..color = color.withValues(alpha: 0.46)
    ..maskFilter = MaskFilter.blur(BlurStyle.normal, radius * 1.6);
  canvas.drawCircle(point, radius * 1.7, halo);
  canvas.drawCircle(point, radius, Paint()..color = color);
}

class _MarkPainter extends CustomPainter {
  const _MarkPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 32);
    const center = Offset(15, 16);
    const branches = [
      (Offset(6, 6), _blue),
      (Offset(25, 5), _mint),
      (Offset(27, 22), _peach),
      (Offset(9, 27), _violet),
    ];
    final line = Paint()
      ..color = const Color(0xFFB9AEDE)
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    for (final (point, _) in branches) {
      canvas.drawLine(center, point, line);
    }
    canvas.drawLine(branches[0].$1, branches[1].$1, line);
    for (final (point, color) in branches) {
      _node(canvas, point, 2.8, color);
    }
    _node(canvas, center, 4.6, _violet);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_MarkPainter oldDelegate) => false;
}

/// A static constellation behind the sign-in form. The central area stays
/// quiet, even on narrow screens or when the keyboard reduces the height.
class MindGraphBackdrop extends CustomPainter {
  const MindGraphBackdrop();

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final glow = Paint()
      ..shader = RadialGradient(
        colors: [_violet.withValues(alpha: 0.12), _violet.withValues(alpha: 0)],
      ).createShader(Rect.fromCircle(center: center, radius: 450));
    canvas.drawRect(Offset.zero & size, glow);

    final dots = <Offset>[];
    for (double x = center.dx % 26; x < size.width; x += 26) {
      for (double y = center.dy % 26; y < size.height; y += 26) {
        dots.add(Offset(x, y));
      }
    }
    canvas.drawPoints(
      ui.PointMode.points,
      dots,
      Paint()
        ..color = const Color(0xFF24262C)
        ..strokeWidth = 1.4
        ..strokeCap = StrokeCap.round,
    );

    if (size.width < 760 || size.height < 430) return;
    final margin = (size.width - 436) / 2;
    const points = [
      Offset(0.32, -0.36),
      Offset(0.68, -0.22),
      Offset(0.25, -0.08),
      Offset(0.54, 0.13),
      Offset(0.87, 0.03),
      Offset(0.23, 0.28),
      Offset(0.77, 0.38),
    ];
    for (final side in [-1, 1]) {
      final positions = [
        for (final point in points)
          Offset(
            center.dx + side * (218 + point.dx * margin),
            center.dy + point.dy * size.height * side,
          ),
      ];
      final link = Paint()
        ..color = const Color(0xFF353047)
        ..strokeWidth = 1.1;
      for (final (a, b) in const [
        (0, 1),
        (1, 2),
        (2, 3),
        (1, 4),
        (3, 4),
        (3, 5),
        (3, 6),
      ]) {
        canvas.drawLine(positions[a], positions[b], link);
      }
      final accent = side < 0 ? _blue : _mint;
      final colors = [accent, _violet, _mint, accent, _violet, _peach, _blue];
      for (var i = 0; i < positions.length; i++) {
        final radius = i == 1 || i == 3 ? 5.0 : 2.5;
        _node(canvas, positions[i], radius, colors[i]);
      }
    }
  }

  @override
  bool shouldRepaint(MindGraphBackdrop oldDelegate) => false;
}
