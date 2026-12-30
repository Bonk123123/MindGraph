import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/di/mind_map_providers.dart';
import '../../../shared/presentation/widgets/app_status.dart';
import '../domain/graph.dart';
import 'graph_canvas.dart';
import 'graph_controller.dart';
import 'graph_painter.dart';
import 'l10n/mind_map_strings.dart';
import 'node_details.dart';

class MindMapPage extends ConsumerWidget {
  const MindMapPage({this.embedded = false, this.emptyMessage, super.key});

  final bool embedded;
  final String? emptyMessage;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = MindMapStrings.of(context);
    final state = ref.watch(graphControllerProvider);
    final controller = ref.read(graphControllerProvider.notifier);
    final body = Column(
      children: [
        TweenAnimationBuilder<double>(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 180),
          tween: Tween(end: state.busy && state.snapshot.hasValue ? 1 : 0),
          builder: (context, value, child) => value == 0
              ? const SizedBox.shrink()
              : ClipRect(
                  child: Align(heightFactor: value, child: child),
                ),
          child: const LinearProgressIndicator(),
        ),
        if (state.failure case final failure?)
          Semantics(
            liveRegion: true,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Text(
                strings.failure(failure),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          ),
        Expanded(
          child: state.snapshot.when(
            loading: () => AppLoading(label: strings.loading),
            error: (_, _) => AppError(
              title: strings.unavailable,
              retryLabel: strings.refresh,
              onRetry: controller.refresh,
            ),
            data: (snapshot) => snapshot.graph.nodes.isEmpty
                ? _EmptyMap(
                    message:
                        emptyMessage ??
                        (embedded ? strings.firstThought : null),
                  )
                : _GraphBrowser(
                    snapshot: snapshot,
                    state: state,
                    controller: controller,
                  ),
          ),
        ),
      ],
    );
    if (embedded) return body;
    return Scaffold(
      appBar: AppBar(
        title: Text(strings.title),
        actions: [
          IconButton(
            tooltip: strings.refresh,
            icon: const Icon(Icons.refresh),
            onPressed: state.busy ? null : controller.refresh,
          ),
        ],
      ),
      body: SafeArea(child: body),
    );
  }
}

class _EmptyMap extends StatelessWidget {
  const _EmptyMap({this.message});

  final String? message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return CustomPaint(
      painter: const MapBackground(),
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CustomPaint(
                size: Size(240, 144),
                painter: EmptyConstellation(),
              ),
              const SizedBox(height: 12),
              Text(
                MindMapStrings.of(context).empty,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge?.copyWith(
                  color: theme.colorScheme.onSurface,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (message != null) ...[
                const SizedBox(height: 8),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 340),
                  child: Text(
                    message!,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _GraphBrowser extends StatelessWidget {
  const _GraphBrowser({
    required this.snapshot,
    required this.state,
    required this.controller,
  });

  final GraphSnapshot snapshot;
  final GraphState state;
  final GraphController controller;

  @override
  Widget build(BuildContext context) {
    final node = snapshot.graph.nodes[state.selectedId];
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 760;
        return Flex(
          direction: wide ? Axis.horizontal : Axis.vertical,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: GraphCanvas(
                key: ObjectKey(controller),
                snapshot: snapshot,
                selectedId: state.selectedId,
                onSelect: controller.select,
                onMove: controller.pin,
                enabled: !state.busy,
                fitLabel: MindMapStrings.of(context).fit,
              ),
            ),
            AnimatedSwitcher(
              duration:
                  MediaQuery.disableAnimationsOf(context) ||
                      !TickerMode.valuesOf(context).enabled
                  ? Duration.zero
                  : const Duration(milliseconds: 320),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              transitionBuilder: (child, animation) => SizeTransition(
                axis: wide ? Axis.horizontal : Axis.vertical,
                child: FadeTransition(opacity: animation, child: child),
                sizeFactor: animation,
              ),
              child: node == null
                  ? const SizedBox.shrink()
                  : SizedBox(
                      key: ValueKey(node.id),
                      width: wide ? 340 : null,
                      height: wide ? null : constraints.maxHeight * 0.42,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          border: BorderDirectional(
                            start: wide
                                ? const BorderSide(color: Color(0xff27292f))
                                : BorderSide.none,
                            top: wide
                                ? BorderSide.none
                                : const BorderSide(color: Color(0xff27292f)),
                          ),
                        ),
                        child: Padding(
                          padding: wide
                              ? const EdgeInsetsDirectional.only(start: 1)
                              : const EdgeInsets.only(top: 1),
                          child: NodeDetails(
                            node: node,
                            snapshot: snapshot,
                            controller: controller,
                            busy: state.busy,
                          ),
                        ),
                      ),
                    ),
            ),
          ],
        );
      },
    );
  }
}
