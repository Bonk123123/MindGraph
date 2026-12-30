// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Russian (`ru`).
class AppLocalizationsRu extends AppLocalizations {
  AppLocalizationsRu([String locale = 'ru']) : super(locale);

  @override
  String get appTitle => 'MindGraph';

  @override
  String get signIn => 'Войти';

  @override
  String get register => 'Зарегистрироваться';

  @override
  String get signOut => 'Выйти';

  @override
  String get username => 'Имя пользователя';

  @override
  String get invalidUsername => 'Введите имя длиной от 1 до 80 символов.';

  @override
  String get invalidRegistrationPassword =>
      'Введите не менее 8 символов и не более 72 байт в UTF-8.';

  @override
  String get duplicateEmail => 'Этот адрес уже зарегистрирован.';

  @override
  String get registrationFailed =>
      'Не удалось зарегистрироваться. Повторите попытку.';

  @override
  String get signOutFailed => 'Не удалось завершить выход.';

  @override
  String get loading => 'Загрузка…';

  @override
  String get openThought => 'Открыть мысль';

  @override
  String get openCluster => 'Открыть кластер';

  @override
  String get mapTab => 'Карта';

  @override
  String get entriesTab => 'Записи';

  @override
  String get draftHint => 'О чём вы думаете?';

  @override
  String get sendEntry => 'Отправить запись';

  @override
  String get processingEntry => 'Обрабатываем запись…';

  @override
  String get savedEntry => 'Запись сохранена';

  @override
  String get checkCredentials => 'Проверьте почту и пароль.';
}
