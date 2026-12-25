import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../features/journal/presentation/l10n/journal_strings.dart';
import '../features/cognition/presentation/l10n/cognition_strings.dart';
import '../l10n/app_localizations.dart';

class HomePage extends StatefulWidget {
  const HomePage({
    required this.onOpenClusters,
    required this.openSearch,
    required this.openEntry,
    super.key,
  });

  final VoidCallback onOpenClusters;
  final VoidCallback openSearch;
  final ValueChanged<String> openEntry;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int _counter = 0;

  Future<void> _openEntry() async {
    final cognition = CognitionStrings.of(context);
    final form = GlobalKey<FormState>();
    var entryId = '';
    final selected = await showDialog<String>(
      context: context,
      builder: (context) {
        void open() {
          if (form.currentState!.validate()) {
            Navigator.pop(context, entryId);
          }
        }

        return AlertDialog(
          title: Text(cognition.openEntryThoughts),
          content: Form(
            key: form,
            child: TextFormField(
              autofocus: true,
              decoration: InputDecoration(labelText: cognition.entryId),
              textInputAction: TextInputAction.go,
              onChanged: (value) => entryId = value.trim(),
              onFieldSubmitted: (_) => open(),
              validator: (_) =>
                  entryId.isEmpty ? cognition.missingEntryId : null,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(cognition.cancel),
            ),
            FilledButton(onPressed: open, child: Text(cognition.open)),
          ],
        );
      },
    );
    if (mounted && selected != null) widget.openEntry(selected);
  }

  @override
  Widget build(BuildContext context) {
    final cognition = CognitionStrings.of(context);
    final strings = AppLocalizations.of(context);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        backgroundColor: theme.colorScheme.inversePrimary,
        title: Text(strings.appTitle),
        actions: [
          Localizations.override(
            context: context,
            delegates: const [JournalStrings.delegate],
            child: Builder(
              builder: (context) => TextButton(
                onPressed: () => context.pushNamed('journal'),
                child: Text(JournalStrings.of(context).title),
              ),
            ),
          ),
          TextButton(
            onPressed: widget.onOpenClusters,
            child: Text(
              Localizations.localeOf(context).languageCode == 'ru'
                  ? 'Кластеры'
                  : 'Clusters',
            ),
          ),
        ],
      ),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(strings.counterLabel),
            Text('$_counter', style: theme.textTheme.headlineMedium),
            FilledButton(
              onPressed: widget.openSearch,
              child: Text(cognition.searchThoughts),
            ),
            OutlinedButton(
              onPressed: _openEntry,
              child: Text(cognition.openEntryThoughts),
            ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => setState(() => _counter++),
        tooltip: strings.increment,
        child: const Icon(Icons.add),
      ),
    );
  }
}
