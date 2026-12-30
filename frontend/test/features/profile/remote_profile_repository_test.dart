import 'package:flutter_test/flutter_test.dart';
import 'package:mindgraph/core/errors/failure.dart';
import 'package:mindgraph/core/network/dio_client.dart';
import 'package:mindgraph/features/profile/application/profile_failure.dart';
import 'package:mindgraph/features/profile/domain/account_changes.dart';
import 'package:mindgraph/features/profile/infrastructure/profile_data_source.dart';
import 'package:mindgraph/features/profile/infrastructure/remote_profile_repository.dart';

void main() {
  test('sends the six account requests and maps both response formats', () async {
    final calls = <(HttpMethod, String, Map<String, Object?>?)>[];
    final repository = RemoteProfileRepository(ProfileDataSource(
      (method, path, {body}) async {
        calls.add((method, path, body));
        if (method == HttpMethod.put || method == HttpMethod.delete) return null;
        return <String, Object?>{
          'created_at': '2026-01-01T00:00:00Z',
          'updated_at': '2026-02-01T00:00:00Z',
          if (path.endsWith('/settings')) ...{
            'user_id': 'user',
            'language': 'en',
            'timezone': 'UTC',
          } else ...{
            'id': 'user',
            'username': 'Ada',
            'email': 'ada@example.org',
          },
        };
      },
    ));
    final profile = await repository.getProfile();
    final settings = await repository.getSettings();
    expect(profile.id, 'user');
    expect(profile.username, 'Ada');
    expect(profile.email, 'ada@example.org');
    expect(settings.userId, 'user');
    expect(settings.language, 'en');
    expect(settings.timezone, 'UTC');
    expect(profile.createdAt, DateTime.utc(2026));
    expect(settings.updatedAt, DateTime.utc(2026, 2));
    expect((await repository.updateProfile(ProfileChanges(email: 'ADA@example.org'))).updatedAt, DateTime.utc(2026, 2));
    expect((await repository.updateSettings(SettingsChanges(timezone: 'UTC'))).createdAt, DateTime.utc(2026));
    await repository.changePassword(PasswordChange('old', 'new pass'));
    await repository.deleteAccount();

    expect(calls.map((call) => (call.$1, call.$2)), [
      (HttpMethod.get, '/users/me'),
      (HttpMethod.get, '/users/me/settings'),
      (HttpMethod.patch, '/users/me'),
      (HttpMethod.patch, '/users/me/settings'),
      (HttpMethod.put, '/users/me/password'),
      (HttpMethod.delete, '/users/me'),
    ]);
    expect(calls.map((call) => call.$3), [
      null,
      null,
      {'email': 'ada@example.org'},
      {'timezone': 'UTC'},
      {'current_password': 'old', 'new_password': 'new pass'},
      null,
    ]);
  });

  test('maps conflicts by endpoint and distinguishes wrong password', () async {
    var failure = Failure.conflict;
    final repository = RemoteProfileRepository(ProfileDataSource(
      (method, path, {body}) async => throw failure,
    ));
    final password = PasswordChange('old', 'password');
    await expectLater(repository.updateProfile(ProfileChanges(email: 'a@b')), throwsA(ProfileFailure.emailTaken));
    await expectLater(repository.changePassword(password), throwsA(ProfileFailure.passwordChanged));
    failure = Failure.forbidden;
    await expectLater(repository.changePassword(password), throwsA(ProfileFailure.wrongPassword));
    await expectLater(repository.deleteAccount(), throwsA(ProfileFailure.unavailable));
    failure = Failure.invalidRequest;
    await expectLater(repository.updateSettings(SettingsChanges(timezone: 'Europe/Unknown')), throwsA(ProfileFailure.invalidInput));
    failure = Failure.serviceUnavailable;
    await expectLater(repository.getProfile(), throwsA(ProfileFailure.unavailable));
  });

  test('malformed data becomes a feature failure', () async {
    final repository = RemoteProfileRepository(ProfileDataSource(
      (method, path, {body}) async => <String, Object?>{
        'id': 'user',
        'username': 'Ada',
        'email': 'ada@example.org',
        'created_at': 'invalid',
      },
    ));
    await expectLater(repository.getProfile(), throwsA(ProfileFailure.unavailable));
    await expectLater(repository.getSettings(), throwsA(ProfileFailure.unavailable));
  });
}
