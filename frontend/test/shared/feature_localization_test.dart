import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mindgraph/app/app.dart';
import 'package:mindgraph/app/di/app_providers.dart';
import 'package:mindgraph/l10n/app_localizations.dart';
import 'package:mindgraph/shared/presentation/widgets/app_status.dart';

void main() {
  const localizedTitles = {'en': 'No entries', 'ru': 'Нет записей'};

  testWidgets('feature strings follow the app locale within their subtree', (
    tester,
  ) async {
    final dispatcher = tester.platformDispatcher;
    dispatcher.localesTestValue = const [Locale('en')];
    addTearDown(dispatcher.clearLocalesTestValue);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => Scaffold(
            body: Localizations.override(
              context: context,
              delegates: [_FeatureDelegate(localizedTitles)],
              child: Builder(
                builder: (context) => AppEmpty(
                  title: Localizations.of<_FeatureStrings>(
                    context,
                    _FeatureStrings,
                  )!.emptyTitle,
                ),
              ),
            ),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [routerProvider.overrideWithValue(router)],
        child: const MindGraphApp(),
      ),
    );
    await tester.pumpAndSettle();

    for (final entry in localizedTitles.entries) {
      dispatcher.localesTestValue = [Locale(entry.key)];
      await tester.pumpAndSettle();

      final context = tester.element(find.byType(AppEmpty));
      expect(Localizations.localeOf(context), Locale(entry.key));
      expect(AppLocalizations.of(context).localeName, entry.key);
      expect(MaterialLocalizations.of(context).closeButtonLabel, isNotEmpty);
      expect(find.text(entry.value), findsOneWidget);
      expect(
        Localizations.of<_FeatureStrings>(
          tester.element(find.byType(Scaffold)),
          _FeatureStrings,
        ),
        isNull,
      );
    }
  });
}

class _FeatureStrings {
  const _FeatureStrings(this.emptyTitle);

  final String emptyTitle;
}

class _FeatureDelegate extends LocalizationsDelegate<_FeatureStrings> {
  const _FeatureDelegate(this.titles);

  final Map<String, String> titles;

  @override
  bool isSupported(Locale locale) => titles.containsKey(locale.languageCode);

  @override
  Future<_FeatureStrings> load(Locale locale) =>
      SynchronousFuture(_FeatureStrings(titles[locale.languageCode]!));

  @override
  bool shouldReload(_FeatureDelegate old) => false;
}
