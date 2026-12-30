import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mindgraph/app/app.dart';
import 'package:mindgraph/app/di/identity_providers.dart';
import '../features/identity/fakes.dart';
import 'package:mindgraph/app/theme/app_theme.dart';
import 'package:mindgraph/shared/presentation/widgets/app_form.dart';
import 'package:mindgraph/shared/presentation/widgets/app_status.dart';
import 'package:mindgraph/shared/presentation/widgets/confirm_destructive_action.dart';

void main() {
  test('both theme schemes meet text contrast targets', () {
    for (final theme in [AppTheme.light, AppTheme.dark]) {
      final c = theme.colorScheme;
      for (final (foreground, background) in [
        (c.onSurface, c.surface),
        (c.onSurfaceVariant, c.surface),
        (c.onPrimary, c.primary),
        (c.primary, c.surface),
        (c.onError, c.error),
        (c.error, c.surface),
      ]) {
        final luminances = [
          foreground.computeLuminance(),
          background.computeLuminance(),
        ]..sort();
        expect(
          (luminances.last + 0.05) / (luminances.first + 0.05),
          greaterThanOrEqualTo(4.5),
        );
      }
    }
  });

  test('both themes give keyboard-focused buttons a visible outline', () {
    const focused = {WidgetState.focused};
    for (final theme in [AppTheme.light, AppTheme.dark]) {
      final colors = theme.colorScheme;
      for (final (style, color) in [
        (theme.filledButtonTheme.style!, colors.onPrimary),
        (theme.outlinedButtonTheme.style!, colors.primary),
        (theme.textButtonTheme.style!, colors.primary),
      ]) {
        expect(style.side!.resolve({}), isNull);
        final outline = BorderSide(color: color, width: 2);
        expect(style.side!.resolve(focused), outline);
      }
    }
  });

  testWidgets('the app uses system dark mode and reduced motion', (
    tester,
  ) async {
    final dispatcher = tester.platformDispatcher;
    dispatcher.platformBrightnessTestValue = Brightness.dark;
    dispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      disableAnimations: true,
    );
    addTearDown(dispatcher.clearPlatformBrightnessTestValue);
    addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionStoreProvider.overrideWithValue(MemorySessionStore()),
        ],
        child: const MindGraphApp(),
      ),
    );
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(Scaffold));
    expect(Theme.of(context).brightness, Brightness.dark);
    expect(Theme.of(context).splashFactory, NoSplash.splashFactory);
    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).themeAnimationStyle,
      AnimationStyle.noAnimation,
    );
  });

  testWidgets('the app stays dark and reacts to motion preferences', (
    tester,
  ) async {
    final dispatcher = tester.platformDispatcher;
    dispatcher.platformBrightnessTestValue = Brightness.light;
    dispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures();
    addTearDown(dispatcher.clearPlatformBrightnessTestValue);
    addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionStoreProvider.overrideWithValue(MemorySessionStore()),
        ],
        child: const MindGraphApp(),
      ),
    );
    await tester.pumpAndSettle();
    ThemeData currentTheme() => Theme.of(tester.element(find.byType(Scaffold)));

    expect(currentTheme().brightness, Brightness.dark);
    expect(currentTheme().splashFactory, AppTheme.dark.splashFactory);

    dispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      disableAnimations: true,
    );
    dispatcher.platformBrightnessTestValue = Brightness.dark;
    await tester.pumpAndSettle();
    final reducedTheme = currentTheme();
    expect(reducedTheme.brightness, Brightness.dark);
    expect(reducedTheme.splashFactory, NoSplash.splashFactory);

    dispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures();
    await tester.pumpAndSettle();
    expect(currentTheme().brightness, Brightness.dark);
    expect(currentTheme().splashFactory, AppTheme.dark.splashFactory);
  });

  testWidgets('loading respects reduced motion and error can be retried', (
    tester,
  ) async {
    await tester.pumpWidget(_screen(const AppLoading(label: 'Loading')));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.pumpWidget(
      _screen(const AppLoading(label: 'Loading'), reduced: true),
    );
    await tester.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Loading'), findsOneWidget);

    await tester.pumpWidget(_screen(const AppEmpty(title: 'No entries')));
    expect(find.text('No entries'), findsOneWidget);

    var retries = 0;
    await tester.pumpWidget(
      _screen(
        AppError(
          title: 'Unable to load',
          retryLabel: 'Retry',
          onRetry: () => retries++,
        ),
      ),
    );
    await tester.tap(find.text('Retry'));
    expect(retries, 1);
  });

  for (final theme in [
    AppTheme.lightReducedMotion,
    AppTheme.darkReducedMotion,
  ]) {
    testWidgets(
      'page routes open and close without motion in ${theme.brightness}',
      (tester) async {
        await tester.pumpWidget(
          _screen(
            Builder(
              builder: (context) => TextButton(
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (context) => Scaffold(
                      body: TextButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: const Text('Back'),
                      ),
                    ),
                  ),
                ),
                child: const Text('Open'),
              ),
            ),
            theme: theme,
          ),
        );

        await tester.tap(find.text('Open'));
        await tester.pump();
        final back = find.text('Back');
        final route = ModalRoute.of(tester.element(back))!;
        expect(route.transitionDuration, Duration.zero);
        expect(route.reverseTransitionDuration, Duration.zero);

        await tester.tap(back);
        await tester.pumpAndSettle();
        expect(find.text('Open'), findsOneWidget);
        expect(back, findsNothing);
      },
    );
  }

  testWidgets('retry is reachable by keyboard when status content scrolls', (
    tester,
  ) async {
    var retries = 0;
    await tester.pumpWidget(
      _screen(
        MediaQuery.withClampedTextScaling(
          minScaleFactor: 2,
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 240,
              height: 160,
              child: AppError(
                title: 'Unable to load',
                message: 'Your entries could not be loaded. Try again later.',
                retryLabel: 'Retry',
                onRetry: () => retries++,
              ),
            ),
          ),
        ),
        theme: AppTheme.dark,
      ),
    );

    final retry = find.widgetWithText(OutlinedButton, 'Retry');
    expect(retry.hitTestable(), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(Focus.of(tester.element(find.text('Retry'))).hasFocus, isTrue);
    expect(retry.hitTestable(), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(retries, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'empty state displays its guidance and runs the supplied action',
    (tester) async {
      var creates = 0;
      await tester.pumpWidget(
        _screen(
          AppEmpty(
            title: 'No entries',
            message: 'Create an entry to get started.',
            action: FilledButton(
              onPressed: () => creates++,
              child: const Text('Create entry'),
            ),
          ),
        ),
      );

      expect(find.text('No entries'), findsOneWidget);
      expect(find.text('Create an entry to get started.'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Create entry'));
      expect(creates, 1);
    },
  );

  testWidgets('loading and errors are announced separately from retry', (
    tester,
  ) async {
    await tester.pumpWidget(_screen(const AppLoading(label: 'Loading')));
    expect(
      tester.getSemantics(find.text('Loading')),
      containsSemantics(label: 'Loading', isLiveRegion: true),
    );

    await tester.pumpWidget(
      _screen(
        AppError(title: 'Unable to load', retryLabel: 'Retry', onRetry: () {}),
      ),
    );
    expect(
      tester.getSemantics(find.text('Unable to load')),
      containsSemantics(label: 'Unable to load', isLiveRegion: true),
    );
    expect(
      tester.getSemantics(find.text('Retry')),
      containsSemantics(
        label: 'Retry',
        isButton: true,
        hasTapAction: true,
        isLiveRegion: false,
      ),
    );
  });

  testWidgets(
    'form validates before calling submit and can disable submission',
    (tester) async {
      final formKey = GlobalKey<FormState>();
      var submits = 0;
      Future<void> render({bool submitting = false}) => tester.pumpWidget(
        _screen(
          AppForm(
            formKey: formKey,
            fields: [
              TextFormField(
                validator: (value) => value!.isEmpty ? 'Required' : null,
              ),
            ],
            submitLabel: 'Save',
            submitting: submitting,
            onSubmit: () => submits++,
          ),
        ),
      );

      await render();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Required'), findsOneWidget);
      expect(submits, 0);
      await tester.enterText(find.byType(TextFormField), 'Example');
      await tester.tap(find.text('Save'));
      expect(submits, 1);
      await render(submitting: true);
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      await tester.tap(find.text('Save'));
      expect(submits, 1);

      await render();
      await tester.tap(find.text('Save'));
      expect(submits, 2);
      expect(find.text('Example'), findsOneWidget);
    },
  );

  for (final theme in [AppTheme.light, AppTheme.dark]) {
    testWidgets('form supports keyboard submission in ${theme.brightness}', (
      tester,
    ) async {
      final fieldFocus = FocusNode();
      addTearDown(fieldFocus.dispose);
      var submits = 0;
      await tester.pumpWidget(
        _screen(
          AppForm(
            formKey: GlobalKey<FormState>(),
            fields: [TextFormField(focusNode: fieldFocus, autofocus: true)],
            submitLabel: 'Save',
            onSubmit: () => submits++,
          ),
          theme: theme,
        ),
      );
      await tester.pump();
      expect(fieldFocus.hasFocus, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(Focus.of(tester.element(find.text('Save'))).hasFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(submits, 1);
    });
  }

  testWidgets('form submit remains reachable with keyboard and validation', (
    tester,
  ) async {
    tester.view.viewInsets = const FakeViewPadding(bottom: 420);
    addTearDown(tester.view.resetViewInsets);
    final formKey = GlobalKey<FormState>();
    var submits = 0;
    await tester.pumpWidget(
      _screen(
        AppForm(
          formKey: formKey,
          fields: List.generate(
            4,
            (index) => TextFormField(
              initialValue: index == 3 ? '' : 'Example',
              validator: (value) => value!.isEmpty ? 'Required' : null,
            ),
          ),
          submitLabel: 'Save',
          onSubmit: () => submits++,
        ),
      ),
    );

    final submit = find.text('Save');
    final lastField = find.byType(TextFormField).last;
    await tester.ensureVisible(submit);
    await tester.pumpAndSettle();
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.text('Required'), findsOneWidget);
    expect(submits, 0);

    await tester.ensureVisible(lastField);
    await tester.enterText(lastField, 'Example');
    await tester.ensureVisible(submit);
    await tester.pumpAndSettle();
    await tester.tap(submit);
    expect(submits, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('destructive confirmation defaults keyboard focus to cancel', (
    tester,
  ) async {
    bool? confirmed;
    await tester.pumpWidget(
      _screen(
        Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              confirmed = await confirmDestructiveAction(
                context,
                title: 'Delete entry?',
                message: 'This permanently deletes the entry.',
                cancelLabel: 'Cancel',
                confirmLabel: 'Delete',
              );
            },
            child: const Text('Open'),
          ),
        ),
        reduced: true,
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final dialogRoute = ModalRoute.of(
      tester.element(find.byType(AlertDialog)),
    )!;
    expect(dialogRoute.transitionDuration, Duration.zero);
    expect(dialogRoute.reverseTransitionDuration, Duration.zero);
    expect(Focus.of(tester.element(find.text('Cancel'))).hasFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(confirmed, isFalse);

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final delete = find.widgetWithText(FilledButton, 'Delete');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(Focus.of(tester.element(find.text('Delete'))).hasFocus, isTrue);
    final deleteButton = tester.widget<FilledButton>(delete);
    final colors = Theme.of(tester.element(delete)).colorScheme;
    expect(
      deleteButton.style!.side!.resolve({WidgetState.focused}),
      BorderSide(color: colors.onError, width: 2),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(confirmed, isTrue);

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(8, 8));
    await tester.pumpAndSettle();
    expect(confirmed, isFalse);
  });
}

Widget _screen(Widget child, {bool reduced = false, ThemeData? theme}) =>
    MaterialApp(
      theme: theme ?? AppTheme.light,
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
          child: Scaffold(body: child),
        ),
      ),
    );
