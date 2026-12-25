import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../features/journal/presentation/l10n/journal_strings.dart';
import '../l10n/app_localizations.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int _counter = 0;

  @override
  Widget build(BuildContext context) {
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
        ],
      ),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(strings.counterLabel),
            Text('$_counter', style: theme.textTheme.headlineMedium),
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
