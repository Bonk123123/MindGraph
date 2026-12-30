import 'dart:convert';

import 'profile.dart';

enum InvalidChange implements Exception {
  empty,
  username,
  email,
  language,
  timezone,
  currentPassword,
  newPassword,
}

final class ProfileChanges {
  factory ProfileChanges({
    String? username,
    String? email,
    Profile? original,
  }) {
    if (username != null) username = validateUsername(username);
    if (email != null) email = validateEmail(email);
    if (username == original?.username) username = null;
    if (email == original?.email) email = null;
    if (username == null && email == null) throw InvalidChange.empty;
    return ProfileChanges._(username, email);
  }

  const ProfileChanges._(this.username, this.email);

  final String? username;
  final String? email;

  static String validateUsername(String input) {
    final value = input.trim();
    if (value.isEmpty || value.runes.length > 80 || value.contains('\u0000')) {
      throw InvalidChange.username;
    }
    return value;
  }

  static String validateEmail(String input) {
    final value = input.trim().toLowerCase();
    // The server performs full mailbox parsing.
    if (utf8.encode(value).length > 254 ||
        !RegExp(r'^[^@\s\x00-\x1f\x7f]+@[^@\s\x00-\x1f\x7f]+$')
            .hasMatch(value)) {
      throw InvalidChange.email;
    }
    return value;
  }
}

final class SettingsChanges {
  factory SettingsChanges({
    String? language,
    String? timezone,
    AccountSettings? original,
  }) {
    if (language != null) language = validateLanguage(language);
    if (timezone != null) timezone = validateTimezone(timezone);
    if (language == original?.language) language = null;
    if (timezone == original?.timezone) timezone = null;
    if (language == null && timezone == null) throw InvalidChange.empty;
    return SettingsChanges._(language, timezone);
  }

  const SettingsChanges._(this.language, this.timezone);

  final String? language;
  final String? timezone;

  // BCP 47 syntax. The server checks the registered language and zone data.
  static final _language = RegExp(
    r'^(?:[a-z]{2,3}(?:-[a-z]{3}){0,3}|[a-z]{4,8})'
    r'(?:-[a-z]{4})?(?:-(?:[a-z]{2}|[0-9]{3}))?'
    r'((?:-(?:[a-z0-9]{5,8}|[0-9][a-z0-9]{3}))*)'
    r'((?:-[a-wy-z0-9](?:-[a-z0-9]{2,8})+)*)'
    r'(?:-x(?:-[a-z0-9]{1,8})+)?$',
    caseSensitive: false,
  );
  static final _privateUse = RegExp(
    r'^x(?:-[a-z0-9]{1,8})+$',
    caseSensitive: false,
  );
  static const _grandfathered = {
    'en-gb-oed', 'i-ami', 'i-bnn', 'i-default', 'i-enochian',
    'i-hak', 'i-klingon', 'i-lux', 'i-mingo', 'i-navajo', 'i-pwn',
    'i-tao', 'i-tay', 'i-tsu', 'sgn-be-fr', 'sgn-be-nl', 'sgn-ch-de',
  };

  static String validateLanguage(String input) {
    if (utf8.encode(input).length > 128) throw InvalidChange.language;
    final value = input.trim();
    final tag = value.toLowerCase();
    if (_privateUse.hasMatch(tag) || _grandfathered.contains(tag)) {
      return value;
    }
    final match = _language.firstMatch(tag);
    if (match == null) throw InvalidChange.language;
    final variants = match[1]!.split('-').skip(1);
    final extensions = match[2]!.split('-').where((part) => part.length == 1);
    if (variants.toSet().length != variants.length ||
        extensions.toSet().length != extensions.length) {
      throw InvalidChange.language;
    }
    return value;
  }

  static final _zone = RegExp(
    r'^[A-Za-z][A-Za-z0-9_+-]*(?:/[A-Za-z][A-Za-z0-9_+-]*)*$',
  );

  static String validateTimezone(String input) {
    final value = input.trim();
    if (value.length > 128 || value == 'Local' || !_zone.hasMatch(value)) {
      throw InvalidChange.timezone;
    }
    return value;
  }
}

final class PasswordChange {
  factory PasswordChange(String current, String next) {
    validateCurrent(current);
    validateNew(next);
    return PasswordChange._(current, next);
  }

  const PasswordChange._(this.current, this.next);

  final String current;
  final String next;

  static void validateCurrent(String value) {
    if (value.isEmpty || utf8.encode(value).length > 72) {
      throw InvalidChange.currentPassword;
    }
  }

  static void validateNew(String value) {
    if (value.runes.length < 8 || utf8.encode(value).length > 72) {
      throw InvalidChange.newPassword;
    }
  }
}
