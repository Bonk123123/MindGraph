import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../../../app/di/identity_providers.dart' show IdentityFailure;
import '../../application/journal_failure.dart';
import '../../domain/entry.dart';

final class JournalStrings {
  const JournalStrings(this._russian);

  static const LocalizationsDelegate<JournalStrings> delegate =
      _JournalDelegate();
  final bool _russian;

  static JournalStrings of(BuildContext context) =>
      Localizations.of<JournalStrings>(context, JournalStrings)!;

  String _text(String english, String russian) => _russian ? russian : english;

  String get title => _text('Journal', 'Дневник');
  String get entry => _text('Entry', 'Запись');
  String get newEntry => _text('New entry', 'Новая запись');
  String get editEntry => _text('Edit entry', 'Редактировать запись');
  String get content => _text('Entry text', 'Текст записи');
  String get save => _text('Save', 'Сохранить');
  String get delete => _text('Delete', 'Удалить');
  String get deleteTitle => _text('Delete entry?', 'Удалить запись?');
  String get deleteMessage => _text(
    'The entry and its processing results will be permanently deleted.',
    'Запись и результаты её обработки будут удалены безвозвратно.',
  );
  String get cancel => _text('Cancel', 'Отмена');
  String get retry => _text('Try again', 'Повторить');
  String get retryProcessing =>
      _text('Retry processing', 'Повторить обработку');
  String get refresh => _text('Refresh', 'Обновить');
  String get loadMore => _text('Load more', 'Загрузить ещё');
  String get loading => _text('Loading…', 'Загрузка…');
  String get saving => _text('Saving…', 'Сохранение…');
  String get empty => _text('No entries', 'Нет записей');
  String get emptyHint => _text(
    'Write your first entry on the mind map.',
    'Напишите первую запись на карте мыслей.',
  );
  String get signedOut =>
      _text('Sign in to view your journal', 'Войдите, чтобы открыть дневник');

  String get email => _text('Email', 'Электронная почта');
  String get password => _text('Password', 'Пароль');
  String get signIn => _text('Sign in', 'Войти');
  String get signingIn => _text('Signing in…', 'Вход…');

  String signInError(IdentityFailure failure) => switch (failure) {
    IdentityFailure.invalidEmail => _text(
      'Enter a valid email address.',
      'Введите действительный адрес электронной почты.',
    ),
    IdentityFailure.invalidPassword => _text(
      'Enter a valid password.',
      'Введите действительный пароль.',
    ),
    IdentityFailure.invalidCredentials => _text(
      'The email or password is incorrect.',
      'Неверная электронная почта или пароль.',
    ),
    _ => _text(
      'Could not sign in. Try again.',
      'Не удалось войти. Повторите попытку.',
    ),
  };

  String status(EntryStatus status) => switch (status) {
    EntryStatus.pending => _text('Pending', 'В очереди'),
    EntryStatus.processing => _text('Processing', 'Обрабатывается'),
    EntryStatus.processed => _text('Processed', 'Обработана'),
    EntryStatus.failed => _text('Processing failed', 'Ошибка обработки'),
    EntryStatus.outdated => _text('Outdated', 'Устарела'),
  };

  String error(Object failure) => switch (failure) {
    InvalidEntryContent.blank => _text('Enter some text.', 'Введите текст.'),
    InvalidEntryContent.tooLong => _text(
      'Use at most 20,000 Unicode code points.',
      'Введите не более 20 000 кодовых точек Unicode.',
    ),
    InvalidEntryContent.containsNul => _text(
      'Remove NUL characters from the text.',
      'Удалите нулевые символы из текста.',
    ),
    JournalFailure.notFound => _text('Entry not found.', 'Запись не найдена.'),
    JournalFailure.unauthorized => _text(
      'Your session has ended. Sign in again.',
      'Сеанс завершён. Войдите снова.',
    ),
    JournalFailure.invalidRequest => _text(
      'The journal request was rejected.',
      'Запрос к дневнику отклонён.',
    ),
    _ => _text(
      'The journal request failed.',
      'Не удалось выполнить запрос к дневнику.',
    ),
  };
}

final class _JournalDelegate extends LocalizationsDelegate<JournalStrings> {
  const _JournalDelegate();

  @override
  bool isSupported(Locale locale) =>
      locale.languageCode == 'en' || locale.languageCode == 'ru';

  @override
  Future<JournalStrings> load(Locale locale) =>
      SynchronousFuture(JournalStrings(locale.languageCode == 'ru'));

  @override
  bool shouldReload(covariant _JournalDelegate old) => false;
}
