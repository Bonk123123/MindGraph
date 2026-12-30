import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../domain/graph.dart';
import 'graph_painter.dart';
import 'graph_viewport.dart';
import 'l10n/mind_map_strings.dart';

class GraphCanvas extends StatefulWidget {
  const GraphCanvas({
    required this.snapshot,
    required this.selectedId,
    required this.onSelect,
    required this.onMove,
    required this.enabled,
    required this.fitLabel,
    super.key,
  });

  final GraphSnapshot snapshot;
  final String? selectedId;
  final ValueChanged<String?> onSelect;
  final void Function(String id, double x, double y) onMove;
  final bool enabled;
  final String fitLabel;

  @override
  State<GraphCanvas> createState() => _GraphCanvasState();
}

class _GraphCanvasState extends State<GraphCanvas>
    with TickerProviderStateMixin {
  late final _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 4600),
  );
  late final _reveal = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 720),
  );
  late final _selection = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 360),
  );
  late final _zoom = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 240),
    value: 1,
  );
  Set<String> _entering = {};
  bool _shown = false;
  String? _previousId;
  GraphViewport? _zoomStart;
  GraphViewport? _viewport;
  Size? _lastSize;
  String? _dragged;
  Offset? _preview;
  final _pointers = <int>{};
  Offset? _singlePointerStart;
  late Offset _lastFocal;
  late double _startScale;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) ||
        !TickerMode.valuesOf(context).enabled) {
      _pulse.stop();
      _reveal.value = 1;
      _selection.value = 1;
      _zoom.value = 1;
    } else if (!_pulse.isAnimating) {
      _pulse.repeat();
      if (!_shown) {
        _entering = widget.snapshot.graph.nodes.keys.toSet();
        _reveal.forward(from: 0);
      }
      _selection.value = 1;
    }
    _shown = true;
  }

  @override
  void dispose() {
    _pulse.dispose();
    _reveal.dispose();
    _selection.dispose();
    _zoom.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(GraphCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_pulse.isAnimating && widget.selectedId != oldWidget.selectedId) {
      _previousId = oldWidget.selectedId;
      _selection.forward(from: 0);
    }
    if (_pulse.isAnimating && widget.snapshot != oldWidget.snapshot) {
      if (_viewport == null && _lastSize != null) {
        final start = GraphViewport.fit(oldWidget.snapshot, _lastSize!);
        final end = GraphViewport.fit(widget.snapshot, _lastSize!);
        if (start.scale != end.scale || start.origin != end.origin) {
          _zoomStart = start;
          _zoom.forward(from: 0);
        }
      }
      final added = widget.snapshot.graph.nodes.keys.toSet()
        ..removeAll(oldWidget.snapshot.graph.nodes.keys);
      if (added.isNotEmpty) {
        _entering = added;
        _reveal.forward(from: 0);
      }
    }
    if (widget.snapshot != oldWidget.snapshot || !widget.enabled) {
      _singlePointerStart = null;
      _dragged = null;
      _preview = null;
    }
  }

  void _start(ScaleStartDetails details, GraphViewport view) {
    if (_zoom.isAnimating) {
      _zoom.stop();
      _viewport = view;
    }
    final start = _singlePointerStart;
    _lastFocal = start ?? details.localFocalPoint;
    _startScale = view.scale;
    _dragged = details.pointerCount == 1 && start != null
        ? view.hitTest(widget.snapshot, start)
        : null;
    _preview = null;
  }

  void _update(ScaleUpdateDetails details, GraphViewport view) {
    final focal = details.localFocalPoint;
    setState(() {
      if (details.pointerCount > 1 || details.scale != 1) {
        _dragged = null;
        _preview = null;
      }
      final id = _dragged;
      if (id == null) {
        _viewport = view.transform(
          _lastFocal,
          focal,
          _startScale * details.scale,
        );
      } else {
        final position = widget.snapshot.placements[id]!;
        final center = _preview ?? Offset(position.x, position.y);
        _preview = center + (focal - _lastFocal) / view.scale;
      }
      _lastFocal = focal;
    });
  }

  void _end(ScaleEndDetails details) {
    final id = _dragged;
    final point = _preview;
    setState(() {
      _dragged = null;
      _preview = null;
    });
    if (widget.enabled &&
        details.pointerCount == 0 &&
        _singlePointerStart != null &&
        id != null &&
        point != null) {
      widget.onMove(id, point.dx, point.dy);
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _zoom,
    builder: (context, _) => LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        _lastSize = size;
        final target = _viewport ?? GraphViewport.fit(widget.snapshot, size);
        final view = _zoom.isAnimating
            ? _zoomStart!.lerp(
                target,
                Curves.easeOutCubic.transform(_zoom.value),
              )
            : target;
        final enabled = widget.enabled;
        final strings = MindMapStrings.of(context);
        final horizontal = size.height < 320;
        final controls = Rect.fromLTWH(
          size.width - (horizontal ? 136 : 48) - 8,
          8,
          horizontal ? 136 : 48,
          horizontal ? 48 : 136,
        );
        final graph = GraphPainter(
          snapshot: widget.snapshot,
          view: view,
          selectedId: widget.selectedId,
          dragged: _dragged,
          preview: _preview,
          controls: controls,
          textScaler: MediaQuery.textScalerOf(context),
          labelStyle: Theme.of(context).textTheme.bodyMedium!,
          direction: Directionality.of(context),
          canvasSize: size,
          pulse: _pulse.isAnimating ? _pulse : null,
          entering: _entering,
          reveal: _reveal,
          previousId: _previousId,
          selection: _selection,
        );

        void zoom(GraphViewport? next) {
          setState(() {
            _zoomStart = view;
            _viewport = next;
            if (_pulse.isAnimating) _zoom.forward(from: 0);
          });
        }

        void zoomBy(double factor) {
          final center = size.center(Offset.zero);
          zoom(target.transform(center, center, target.scale * factor));
        }

        return Stack(
          fit: StackFit.expand,
          children: [
            const RepaintBoundary(child: CustomPaint(painter: MapBackground())),
            Listener(
              onPointerDown: (event) {
                _pointers.add(event.pointer);
                _singlePointerStart = _pointers.length == 1
                    ? event.localPosition
                    : null;
              },
              onPointerUp: (event) => _pointers.remove(event.pointer),
              onPointerCancel: (event) {
                _pointers.remove(event.pointer);
                _singlePointerStart = null;
              },
              onPointerSignal: (event) {
                if (event is PointerScrollEvent && enabled) {
                  GestureBinding.instance.pointerSignalResolver.register(
                    event,
                    (_) {
                      final factor = math.exp(-event.scrollDelta.dy / 300);
                      final point = event.localPosition;
                      zoom(
                        target.transform(point, point, target.scale * factor),
                      );
                    },
                  );
                }
              },
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                dragStartBehavior: DragStartBehavior.down,
                onTapUp: enabled
                    ? (details) => widget.onSelect(
                        view.hitTest(widget.snapshot, details.localPosition),
                      )
                    : null,
                onScaleStart: enabled
                    ? (details) => _start(details, view)
                    : null,
                onScaleUpdate: enabled
                    ? (details) => _update(details, _viewport ?? view)
                    : null,
                onScaleEnd: enabled ? _end : null,
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: graph,
                    child: RepaintBoundary(
                      child: CustomPaint(painter: GraphLabelsPainter(graph)),
                    ),
                  ),
                ),
              ),
            ),
            if (controls.left >= 0 && controls.bottom <= size.height)
              Positioned.fromRect(
                rect: controls,
                child: Material(
                  color: const Color(0xff14161b),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: const BorderSide(color: Color(0xff2b2d34)),
                  ),
                  child: Flex(
                    direction: horizontal ? Axis.horizontal : Axis.vertical,
                    children: [
                      Expanded(
                        child: IconButton(
                          tooltip: strings.zoomIn,
                          color: const Color(0xffe3e4eb),
                          icon: const Icon(Icons.add),
                          onPressed: enabled ? () => zoomBy(1.3) : null,
                        ),
                      ),
                      Expanded(
                        child: IconButton(
                          tooltip: strings.zoomOut,
                          color: const Color(0xffe3e4eb),
                          icon: const Icon(Icons.remove),
                          onPressed: enabled ? () => zoomBy(1 / 1.3) : null,
                        ),
                      ),
                      Expanded(
                        child: IconButton(
                          tooltip: widget.fitLabel,
                          color: const Color(0xffe3e4eb),
                          icon: const Icon(Icons.fit_screen_outlined),
                          onPressed: enabled ? () => zoom(null) : null,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    ),
  );
}
