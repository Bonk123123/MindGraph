import 'package:flutter_test/flutter_test.dart';
import 'package:mindgraph/features/profile/domain/account_changes.dart';

void main() {
  test('mixed-width passwords enforce the byte limit on both fields', () {
    final atLimit = '${'\u{1F600}' * 17}a\u20AC';
    final overLimit = '${atLimit}a';
    final change = PasswordChange(atLimit, atLimit);
    expect(change.current, atLimit);
    expect(change.next, atLimit);
    expect(
      () => PasswordChange(overLimit, atLimit),
      throwsA(InvalidChange.currentPassword),
    );
    expect(
      () => PasswordChange(atLimit, overLimit),
      throwsA(InvalidChange.newPassword),
    );
  });

  test('new passwords count code points and UTF-8 bytes independently', () {
    expect(() => PasswordChange('old', '😀' * 7), throwsA(InvalidChange.newPassword));
    expect(PasswordChange('old', '😀' * 8).next, '😀' * 8);
    expect(PasswordChange('old', '😀' * 18).next, '😀' * 18);
    expect(
      () => PasswordChange('old', '${'😀' * 18}a'),
      throwsA(InvalidChange.newPassword),
    );
    expect(PasswordChange('old', 'é' * 36).next, 'é' * 36);
    expect(() => PasswordChange('old', 'é' * 37), throwsA(InvalidChange.newPassword));
    expect(PasswordChange('old', 'e\u0301' * 4).next, 'e\u0301' * 4);
  });

  test('mixed scripts and combining marks count as individual code points', () {
    const seven = '😀é漢e\u0301ab';
    const eight = '${seven}c';
    expect(
      () => PasswordChange('old', seven),
      throwsA(InvalidChange.newPassword),
    );
    expect(PasswordChange('old', eight).next, eight);
  });

  test('current password allows short legacy values and neither value is trimmed', () {
    final change = PasswordChange(' ', ' 123456 ');
    expect(change.current, ' ');
    expect(change.next, ' 123456 ');
    expect(() => PasswordChange('', 'password'), throwsA(InvalidChange.currentPassword));
    expect(PasswordChange('a' * 72, 'password').current, 'a' * 72);
    expect(() => PasswordChange('a' * 73, 'password'), throwsA(InvalidChange.currentPassword));
  });

  test('profile patches normalize values and enforce independent limits', () {
    final changes = ProfileChanges(username: ' Ada ', email: ' A@EXAMPLE.ORG ');
    expect(changes.username, 'Ada');
    expect(changes.email, 'a@example.org');
    expect(() => ProfileChanges(), throwsA(InvalidChange.empty));
    expect(ProfileChanges(username: '😀' * 80).email, isNull);
    for (final name in [' ', 'a\u0000b', '😀' * 81]) {
      expect(() => ProfileChanges(username: name), throwsA(InvalidChange.username));
    }
    for (final email in ['@x', 'a@', 'a@@x', 'a b@x', '${'é' * 127}@x']) {
      expect(() => ProfileChanges(email: email), throwsA(InvalidChange.email));
    }
    expect(ProfileChanges(email: '${'é' * 126}@x').username, isNull);
  });

  test('language counts input bytes before trimming', () {
    final atLimit = 'en${' ' * 126}';
    expect(SettingsChanges(language: atLimit).language, 'en');
    expect(
      () => SettingsChanges(language: '$atLimit '),
      throwsA(InvalidChange.language),
    );
  });

  test('settings accept BCP 47 tags and IANA identifiers', () {
    expect(() => SettingsChanges(), throwsA(InvalidChange.empty));
    for (final tag in ['en', 'ru-RU', 'zh-Hant-TW', 'es-419', 'en-US-u-ca-gregory', 'de-CH-1901']) {
      expect(SettingsChanges(language: ' $tag ').language, tag);
    }
    for (final tag in [
      'en_US',
      'en-',
      'e',
      'en--US',
      'en-US-GB',
      'de-1901-1901',
      'en-u-ca-u-nu',
      'en-x',
      'x-${'a-' * 64}a',
    ]) {
      expect(() => SettingsChanges(language: tag), throwsA(InvalidChange.language));
    }
    for (final zone in ['UTC', 'America/Argentina/Buenos_Aires', 'Etc/GMT+5', 'Asia/Kolkata']) {
      expect(SettingsChanges(timezone: ' $zone ').timezone, zone);
    }
    for (final zone in ['', 'Local', '/UTC', '../UTC', 'Europe//London', 'GMT+02:00', 'a' * 129]) {
      expect(() => SettingsChanges(timezone: zone), throwsA(InvalidChange.timezone));
    }
  });
}
