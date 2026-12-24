import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';

class HomePage extends StatefulWidget {
  const HomePage({this.onOpenClusters, super.key});

  final VoidCallback? onOpenClusters;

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
          if (widget.onOpenClusters != null)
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
