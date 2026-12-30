import 'package:mindgraph/features/profile/domain/account_changes.dart';
import 'package:mindgraph/features/profile/domain/profile.dart';
import 'package:mindgraph/features/profile/domain/profile_repository.dart';
import 'package:mocktail/mocktail.dart';

final class MockProfileRepository extends Mock implements ProfileRepository {}

final timestamp = DateTime.utc(2026, 1, 1);
final profile = Profile(
  id: 'user',
  username: 'Ada',
  email: 'ada@example.org',
  createdAt: timestamp,
  updatedAt: timestamp,
);
final settings = AccountSettings(
  userId: 'user',
  language: 'en',
  timezone: 'UTC',
  createdAt: timestamp,
  updatedAt: timestamp,
);

void registerChanges() {
  registerFallbackValue(ProfileChanges(username: 'Ada'));
  registerFallbackValue(SettingsChanges(language: 'en'));
  registerFallbackValue(PasswordChange('old', 'password'));
}

MockProfileRepository loadedRepository() {
  final repository = MockProfileRepository();
  when(repository.getProfile).thenAnswer((_) async => profile);
  when(repository.getSettings).thenAnswer((_) async => settings);
  return repository;
}
