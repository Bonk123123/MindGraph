import 'package:flutter/material.dart';

import '../application/cognition_actions.dart';
import '../domain/thought.dart';
import 'l10n/cognition_strings.dart';

enum _EditorValidation { missingSelection }

class ThoughtEditor extends StatefulWidget {
  const ThoughtEditor({
    required this.source,
    required this.thought,
    required this.onCreate,
    required this.onUpdate,
    super.key,
  });

  final EntrySource source;
  final Thought? thought;
  final Future<void> Function(
    SourceSpan span,
    String title,
    String content,
    ThoughtType type,
  )
  onCreate;
  final Future<void> Function(ThoughtChanges changes) onUpdate;

  @override
  State<ThoughtEditor> createState() => _ThoughtEditorState();
}

class _ThoughtEditorState extends State<ThoughtEditor> {
  final _form = GlobalKey<FormState>();
  late final _title = TextEditingController(text: widget.thought?.title);
  late final _content = TextEditingController(text: widget.thought?.content);
  late final _importance = TextEditingController(
    text: widget.thought?.importance.toString(),
  );
  late ThoughtType _type = widget.thought?.type ?? ThoughtType.observation;
  TextSelection? _selection;
  Object? _error;
  bool _saving = false;

  @override
  void dispose() {
    _title.dispose();
    _content.dispose();
    _importance.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final thought = widget.thought;
    final selection = _selection;
    final span = selection == null
        ? null
        : SourceSpan.fromSelection(
            widget.source,
            selection.start,
            selection.end,
          );
    if (thought == null && span == null) {
      setState(() => _error = _EditorValidation.missingSelection);
      return;
    }

    setState(() {
      _error = null;
      _saving = true;
    });
    try {
      if (thought == null) {
        await widget.onCreate(span!, _title.text, _content.text, _type);
      } else {
        final changes = thought.changesFor(
          title: _title.text,
          content: _content.text,
          type: _type,
          importance: double.parse(_importance.text),
        );
        if (!changes.isEmpty) await widget.onUpdate(changes);
      }
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = CognitionStrings.of(context);
    final creating = widget.thought == null;
    final error = _error;
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        title: Text(creating ? strings.addThought : strings.editThought),
        scrollable: true,
        constraints: const BoxConstraints(maxWidth: 540),
        content: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              if (creating) ...[
                Text(strings.selectPassage),
                SelectableText(
                  widget.source.text,
                  onSelectionChanged: (selection, _) {
                    if (SourceSpan.fromSelection(
                          widget.source,
                          selection.start,
                          selection.end,
                        ) !=
                        null) {
                      setState(() {
                        _selection = selection;
                        if (_error == _EditorValidation.missingSelection) {
                          _error = null;
                        }
                      });
                    }
                  },
                ),
                if (_selection case final selection?)
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          strings.selectedPassage(
                            widget.source.text.substring(
                              selection.start,
                              selection.end,
                            ),
                          ),
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      IconButton(
                        tooltip: strings.clearPassage,
                        onPressed: _saving
                            ? null
                            : () => setState(() => _selection = null),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
              ],
              TextFormField(
                controller: _title,
                enabled: !_saving,
                decoration: InputDecoration(
                  labelText: strings.title,
                  prefixIcon: const Icon(Icons.title_rounded),
                ),
                validator: (value) => validThoughtText(value ?? '', 200)
                    ? null
                    : strings.invalidTitle,
              ),
              TextFormField(
                controller: _content,
                enabled: !_saving,
                minLines: 2,
                maxLines: 6,
                decoration: InputDecoration(labelText: strings.content),
                validator: (value) => validThoughtText(value ?? '', 20000)
                    ? null
                    : strings.invalidContent,
              ),
              DropdownButtonFormField<ThoughtType>(
                initialValue: _type,
                isExpanded: true,
                borderRadius: BorderRadius.circular(14),
                decoration: InputDecoration(
                  labelText: strings.type,
                  prefixIcon: const Icon(Icons.category_outlined),
                ),
                items: [
                  for (final type in ThoughtType.values)
                    DropdownMenuItem(
                      value: type,
                      child: Text(strings.typeLabel(type)),
                    ),
                ],
                onChanged: _saving ? null : (type) => _type = type!,
              ),
              if (!creating)
                TextFormField(
                  controller: _importance,
                  enabled: !_saving,
                  decoration: InputDecoration(
                    labelText: strings.importance,
                    prefixIcon: const Icon(Icons.star_outline_rounded),
                  ),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  validator: (value) {
                    final number = double.tryParse(value ?? '');
                    return number != null && number >= 0 && number <= 1
                        ? null
                        : strings.invalidImportance;
                  },
                ),
              if (error != null)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    error == _EditorValidation.missingSelection
                        ? strings.missingSelection
                        : strings.error(error),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : () => Navigator.pop(context),
            child: Text(
              error is CognitionFailure ? strings.close : strings.cancel,
            ),
          ),
          FilledButton(
            onPressed: _saving || error is CognitionFailure ? null : _save,
            child: Text(_saving ? strings.saving : strings.save),
          ),
        ],
      ),
    );
  }
}
