import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/di/mind_map_providers.dart';
import '../../../shared/presentation/widgets/confirm_destructive_action.dart';
import '../domain/graph.dart';
import '../domain/relation.dart';
import 'graph_controller.dart';
import 'graph_painter.dart';
import 'l10n/mind_map_strings.dart';

class NodeDetails extends ConsumerWidget {
  const NodeDetails({
    required this.node,
    required this.snapshot,
    required this.controller,
    required this.busy,
    super.key,
  });

  final GraphNode node;
  final GraphSnapshot snapshot;
  final GraphController controller;
  final bool busy;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = MindMapStrings.of(context);
    final thought = node.type == NodeType.thought;
    final theme = Theme.of(context);
    final pinned = snapshot.placements[node.id]!.pinned;
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainer,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  thought ? strings.thought : strings.cluster,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: theme.brightness == Brightness.dark
                        ? graphNodeColor(node)
                        : theme.colorScheme.primary,
                  ),
                ),
              ),
              if (pinned)
                Flexible(
                  child: TextButton.icon(
                    onPressed: busy ? null : () => controller.unpin(node.id),
                    icon: const Icon(Icons.push_pin),
                    label: Text(strings.unpin, overflow: TextOverflow.ellipsis),
                  ),
                ),
              IconButton(
                tooltip: strings.close,
                onPressed: busy ? null : () => controller.select(null),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          Text(node.title, style: theme.textTheme.titleLarge),
          Text('${strings.importance} ${node.importance}'),
          if (node.content.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: SelectableText(node.content),
            ),
          for (final id in node.clusterIds)
            if (snapshot.graph.nodes[id] case final cluster?)
              ActionChip(
                avatar: Icon(
                  Icons.circle,
                  size: 12,
                  color: graphNodeColor(cluster),
                ),
                label: Text(cluster.title),
                onPressed: busy ? null : () => controller.select(id),
              ),
          if (thought) ..._relations(context, ref, strings),
        ],
      ),
    );
  }

  List<Widget> _relations(
    BuildContext context,
    WidgetRef ref,
    MindMapStrings strings,
  ) {
    final provider = thoughtRelationsProvider(node.id);
    final relations = ref.watch(provider);
    final targets = snapshot.graph.nodes.values
        .where((item) => item.type == NodeType.thought && item.id != node.id)
        .toList();
    return [
      const Divider(),
      Row(
        children: [
          Expanded(
            child: Text(
              strings.relations,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          IconButton(
            tooltip: strings.add,
            icon: const Icon(Icons.add_link),
            onPressed: busy || targets.isEmpty
                ? null
                : () => _edit(context, targets),
          ),
        ],
      ),
      ...relations.when(
        loading: () => <Widget>[const LinearProgressIndicator()],
        error: (_, _) => <Widget>[
          Text(strings.listError),
          TextButton(
            onPressed: () => ref.invalidate(provider),
            child: Text(strings.refresh),
          ),
        ],
        data: (items) => [
          for (final item in items) _relationTile(context, strings, item),
        ],
      ),
    ];
  }

  Widget _relationTile(
    BuildContext context,
    MindMapStrings strings,
    Relation relation,
  ) {
    final other = relation.otherThought(node.id);
    final target = snapshot.graph.nodes[other];
    final title = target?.title ?? other;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(title),
      subtitle: Text('${strings.similarity} ${relation.similarity.value}'),
      onTap: busy || target == null ? null : () => controller.select(other),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: strings.edit,
            icon: const Icon(Icons.edit_outlined),
            onPressed: busy ? null : () => _edit(context, const [], relation),
          ),
          IconButton(
            tooltip: strings.delete,
            icon: const Icon(Icons.delete_outline),
            onPressed: busy
                ? null
                : () async {
                    final confirmed = await confirmDestructiveAction(
                      context,
                      title: strings.delete,
                      message: title,
                      cancelLabel: strings.cancel,
                      confirmLabel: strings.delete,
                    );
                    if (context.mounted && confirmed) {
                      await controller.deleteRelation(relation.id);
                    }
                  },
          ),
        ],
      ),
    );
  }

  Future<void> _edit(
    BuildContext context,
    List<GraphNode> targets, [
    Relation? relation,
  ]) async {
    final strings = MindMapStrings.of(context);
    final form = GlobalKey<FormState>();
    String? target;
    double? similarity;
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(relation == null ? strings.add : strings.edit),
        content: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (relation == null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: DropdownButtonFormField<String>(
                    isExpanded: true,
                    decoration: InputDecoration(labelText: strings.target),
                    items: [
                      for (final item in targets)
                        DropdownMenuItem(
                          value: item.id,
                          child: Text(
                            item.title,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    validator: (value) => value == null ? strings.target : null,
                    onChanged: (value) => target = value,
                  ),
                ),
              TextFormField(
                initialValue: relation?.similarity.value.toString(),
                decoration: InputDecoration(labelText: strings.similarity),
                keyboardType: const TextInputType.numberWithOptions(
                  signed: true,
                  decimal: true,
                ),
                validator: (text) {
                  similarity = double.tryParse(
                    (text ?? '').replaceAll(',', '.'),
                  );
                  return Similarity.isValid(similarity)
                      ? null
                      : strings.invalidSimilarity;
                },
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(strings.cancel),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) Navigator.pop(context, true);
            },
            child: Text(strings.save),
          ),
        ],
      ),
    );
    if (!context.mounted || saved != true) return;
    if (relation == null) {
      await controller.createRelation(node.id, target!, similarity!);
    } else {
      await controller.updateRelation(relation.id, similarity!);
    }
  }
}
