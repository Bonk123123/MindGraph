import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/cognition/presentation/l10n/cognition_strings.dart';
import '../features/insights/presentation/l10n/insights_strings.dart';
import '../features/journal/presentation/l10n/journal_strings.dart';
import '../features/profile/presentation/l10n/profile_strings.dart';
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
      builder: (context, child) =>
          ProviderScope(overrides: [thoughtsControllerOverride], child: child!),
      onGenerateTitle: (context) => AppLocalizations.of(context).appTitle,
      localizationsDelegates: const [
        ...AppLocalizations.localizationsDelegates,
        CognitionStrings.delegate,
        InsightsStrings.delegate,
        JournalStrings.delegate,
        ProfileStrings.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      debugShowCheckedModeBanner: false,
      theme: reducedMotion ? AppTheme.darkReducedMotion : AppTheme.dark,
      themeAnimationStyle: reducedMotion ? AnimationStyle.noAnimation : null,
    );
  }
}
