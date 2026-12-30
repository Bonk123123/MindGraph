import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mindgraph/app/di/app_providers.dart';

import '../integration_test/app_journeys.dart';
import '../integration_test/controlled_api.dart';

void main() {
  appJourneys();

  testWidgets(
    'a failed send keeps the draft and only the map accepts new entries',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 568);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetViewInsets);
      final api = ControlledApi();
      api.responses.addAll({
        'POST /auth/login': (_) => {
          'access_token': 'access',
          'refresh_token': 'refresh',
          'token_type': 'Bearer',
          'expires_in': 3600,
        },
        'GET /entries': (_) => [],
        'GET /graph': (_) => {'nodes': [], 'edges': []},
        'POST /entries': (_) => ResponseBody.fromString('', 503),
      });
      await api.mount(tester);
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'ada@example.test');
      await tester.enterText(fields.at(1), 'password');
      await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
      await tester.pumpAndSettle();
      final composer = find.byType(TextField);
      const draft =
          'An idea for the weekend.\nWrite a short story.\nStart with the ending.';
      await tester.enterText(composer, draft);
      tester.view.viewInsets = const FakeViewPadding(bottom: 290);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Send entry'));
      await tester.pumpAndSettle();
      expect(api.count('POST /entries'), 1);
      expect(find.text('The journal request failed.'), findsOneWidget);
      expect(tester.widget<TextField>(composer).controller!.text, draft);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Entries'));
      await tester.pumpAndSettle();
      expect(composer, findsNothing);
      await tester.tap(find.text('Map'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(composer).controller!.text, draft);
      await tester.tap(find.byTooltip('Show menu'));
      await tester.pumpAndSettle();
      expect(find.text('Search thoughts').hitTestable(), findsOneWidget);
      expect(find.text('Account settings').hitTestable(), findsOneWidget);
      expect(find.text('Sign out').hitTestable(), findsOneWidget);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(find.text('Sign out'), findsNothing);
      expect(tester.widget<TextField>(composer).controller!.text, draft);
    },
  );

  testWidgets('the shell follows the locale and rejects external return URLs', (
    tester,
  ) async {
    final dispatcher = tester.platformDispatcher;
    dispatcher.localesTestValue = const [Locale('ru')];
    addTearDown(dispatcher.clearLocalesTestValue);
    final api = ControlledApi();
    final container = await api.mount(tester);
    expect(find.text('Зарегистрироваться'), findsOneWidget);
    container.read(routerProvider).go('/sign-in?from=%2F%2Fexample.test');
    await tester.pumpAndSettle();
    expect(find.widgetWithText(FilledButton, 'Войти'), findsOneWidget);
    expect(api.calls, isEmpty);
    api.responses['GET /graph'] = (_) => {'nodes': [], 'edges': []};
    api.responses['GET /entries'] = (_) => [];
    api.responses['POST /auth/login'] = (_) => {
      'access_token': 'access',
      'refresh_token': 'refresh',
      'token_type': 'Bearer',
      'expires_in': 3600,
    };
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'ada@example.test');
    await tester.enterText(fields.at(1), 'password');
    await tester.tap(find.widgetWithText(FilledButton, 'Войти'));
    await tester.pumpAndSettle();
    expect(
      container.read(routerProvider).routeInformationProvider.value.uri.path,
      '/',
    );
    expect(find.text('Карта'), findsOneWidget);
    expect(find.text('Записи'), findsOneWidget);
    expect(find.text('О чём вы думаете?'), findsOneWidget);
    await tester.tap(find.text('Записи'));
    await tester.pumpAndSettle();
    expect(find.text('Нет записей'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.byTooltip('Показать меню'));
    await tester.pumpAndSettle();
    expect(find.text('Кластеры'), findsOneWidget);
    expect(find.text('Выйти'), findsOneWidget);
  });
}
