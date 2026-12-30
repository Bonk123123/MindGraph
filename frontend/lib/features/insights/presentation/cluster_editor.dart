import 'package:flutter/material.dart';

import '../domain/cluster.dart';
import '../domain/cluster_changes.dart';
import 'l10n/insights_strings.dart';

class ClusterEditor extends StatefulWidget {
  const ClusterEditor({
    required this.cluster,
    required this.strings,
    super.key,
  });

  final Cluster cluster;
  final InsightsStrings strings;

  @override
  State<ClusterEditor> createState() => _ClusterEditorState();
}

class _ClusterEditorState extends State<ClusterEditor> {
  late final _title = TextEditingController(text: widget.cluster.title);
  late final _description = TextEditingController(
    text: widget.cluster.description,
  );
  late final _importance = TextEditingController(
    text: widget.cluster.importance.toString(),
  );
  ClusterChangeError? _error;

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    _importance.dispose();
    super.dispose();
  }

  void _save() {
    try {
      final importance = double.tryParse(
        _importance.text.trim().replaceAll(',', '.'),
      );
      if (importance == null) throw ClusterChangeError.importance;
      final changes = ClusterChanges.fromEdit(
        widget.cluster,
        title: _title.text,
        description: _description.text,
        importance: importance,
      );
      Navigator.pop(context, changes);
    } on ClusterChangeError catch (error) {
      setState(() => _error = error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = widget.strings;
    return AlertDialog(
      scrollable: true,
      constraints: const BoxConstraints(maxWidth: 540),
      title: Text(strings.edit),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 16,
        children: [
          TextField(
            controller: _title,
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(
              labelText: strings.title,
              prefixIcon: const Icon(Icons.title_rounded),
            ),
          ),
          TextField(
            controller: _description,
            minLines: 2,
            maxLines: 5,
            decoration: InputDecoration(labelText: strings.description),
          ),
          TextField(
            controller: _importance,
            decoration: InputDecoration(
              labelText: strings.importance,
              prefixIcon: const Icon(Icons.star_outline_rounded),
            ),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
          ),
          if (_error case final error?)
            Semantics(
              liveRegion: true,
              child: Text(
                strings.invalid(error),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(strings.cancel),
        ),
        FilledButton(onPressed: _save, child: Text(strings.save)),
      ],
    );
  }
}
