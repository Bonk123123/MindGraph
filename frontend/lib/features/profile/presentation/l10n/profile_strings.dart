import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../application/profile_failure.dart';
import '../../domain/account_changes.dart';

final class ProfileStrings {
  const ProfileStrings(this._russian);

  static const delegate = _ProfileDelegate();

  static ProfileStrings of(BuildContext context) =>
      Localizations.of<ProfileStrings>(context, ProfileStrings)!;

  final bool _russian;

  String _text(String en, String ru) => _russian ? ru : en;

  String get title => _text('Profile', 'Профиль');
  String get loading => _text('Loading…', 'Загрузка…');
  String get signedOut => _text(
    'Sign in to manage your account.',
    'Войдите, чтобы управлять аккаунтом.',
  );
  String get retry => _text('Retry', 'Повторить');
  String get personalDetails => _text('Personal details', 'Личные данные');
  String get security => _text('Security', 'Безопасность');
  String get username => _text('Username', 'Имя пользователя');
  String get email => _text('Email', 'Электронная почта');
  String get saveProfile => _text('Save profile', 'Сохранить профиль');
  String get settings => _text('Account settings', 'Настройки аккаунта');
  String get language => _text('Language', 'Язык');
  String get timezone => _text('Time zone', 'Часовой пояс');
  String get saveSettings => _text('Save settings', 'Сохранить настройки');
  String get saved => _text('Saved', 'Сохранено');
  String get currentPassword => _text('Current password', 'Текущий пароль');
  String get newPassword => _text('New password', 'Новый пароль');
  String get changePassword => _text('Change password', 'Изменить пароль');
  String get signOutNotice => _text(
    'Changing your password signs you out on all devices.',
    'После смены пароля вы выйдете из аккаунта на всех устройствах.',
  );
  String get delete => _text('Delete account', 'Удалить аккаунт');
  String get deleteMessage => _text(
    'Permanently delete your account and all its data?',
    'Удалить аккаунт и все его данные без возможности восстановления?',
  );
  String get cancel => _text('Cancel', 'Отмена');

  String invalid(InvalidChange error) => switch (error) {
    InvalidChange.empty => _text(
      'Change at least one field.',
      'Измените хотя бы одно поле.',
    ),
    InvalidChange.username => _text(
      'Enter a username of 1–80 characters.',
      'Введите имя длиной от 1 до 80 символов.',
    ),
    InvalidChange.email => _text(
      'Enter a valid email address.',
      'Введите корректный адрес электронной почты.',
    ),
    InvalidChange.language => _text(
      'Enter a language tag such as en or en-GB.',
      'Введите языковой тег, например ru или ru-RU.',
    ),
    InvalidChange.timezone => _text(
      'Enter an IANA time zone such as Europe/London or UTC.',
      'Введите часовой пояс IANA, например Europe/Moscow или UTC.',
    ),
    InvalidChange.currentPassword => _text(
      'Enter your current password (up to 72 UTF-8 bytes).',
      'Введите текущий пароль (до 72 байт в UTF-8).',
    ),
    InvalidChange.newPassword => _text(
      'Use at least 8 characters and at most 72 UTF-8 bytes.',
      'Используйте не менее 8 символов и не более 72 байт в UTF-8.',
    ),
  };

  String failure(ProfileFailure error) => switch (error) {
    ProfileFailure.invalidInput => _text(
      'Check the values and try again.',
      'Проверьте введённые данные и повторите попытку.',
    ),
    ProfileFailure.emailTaken => _text(
      'This email is already in use.',
      'Этот адрес уже используется.',
    ),
    ProfileFailure.wrongPassword => _text(
      'The current password is incorrect.',
      'Текущий пароль неверен.',
    ),
    ProfileFailure.passwordChanged => _text(
      'Your password changed during this request. Try again.',
      'Пароль изменился во время запроса. Повторите попытку.',
    ),
    ProfileFailure.unavailable => _text(
      'The service is unavailable. Try again later.',
      'Сервис недоступен. Повторите попытку позже.',
    ),
    ProfileFailure.sessionCleanup => _text(
      'Could not clear the saved session.',
      'Не удалось очистить сохранённую сессию.',
    ),
  };
}

final class _ProfileDelegate extends LocalizationsDelegate<ProfileStrings> {
  const _ProfileDelegate();

  @override
  bool isSupported(Locale locale) =>
      const {'en', 'ru'}.contains(locale.languageCode);

  @override
  Future<ProfileStrings> load(Locale locale) =>
      SynchronousFuture(ProfileStrings(locale.languageCode == 'ru'));

  @override
  bool shouldReload(_ProfileDelegate old) => false;
}
