import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_localizations.dart';
import 'di/app_providers.dart';
import 'theme/app_theme.dart';

class MindGraphApp extends ConsumerWidget {
  const MindGraphApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    return MaterialApp.router(
      routerConfig: ref.watch(routerProvider),
      onGenerateTitle: (context) => AppLocalizations.of(context).appTitle,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: reducedMotion ? AppTheme.lightReducedMotion : AppTheme.light,
      darkTheme: reducedMotion ? AppTheme.darkReducedMotion : AppTheme.dark,
      themeAnimationStyle: reducedMotion ? AnimationStyle.noAnimation : null,
    );
  }
}
