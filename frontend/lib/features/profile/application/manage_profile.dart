import '../domain/account_changes.dart';
import '../domain/profile.dart';
import '../domain/profile_repository.dart';
import 'profile_failure.dart';

final class ManageProfile {
  const ManageProfile(this._repository, this._invalidateSession);

  final ProfileRepository _repository;
  final Future<void> Function() _invalidateSession;

  Future<Account> load() async {
    final profile = await _repository.getProfile();
    final settings = await _repository.getSettings();
    if (profile.id != settings.userId) throw ProfileFailure.unavailable;
    return (profile: profile, settings: settings);
  }

  Future<Profile> updateProfile(Profile original, String username, String email) async {
    final updated = await _repository.updateProfile(
      ProfileChanges(original: original, username: username, email: email),
    );
    if (updated.id != original.id) throw ProfileFailure.unavailable;
    return updated;
  }

  Future<AccountSettings> updateSettings(
    AccountSettings original,
    String language,
    String timezone,
  ) async {
    final updated = await _repository.updateSettings(
      SettingsChanges(original: original, language: language, timezone: timezone),
    );
    if (updated.userId != original.userId) throw ProfileFailure.unavailable;
    return updated;
  }

  Future<void> changePassword(String current, String next) async {
    await _repository.changePassword(PasswordChange(current, next));
    await _invalidateSession();
  }

  Future<void> deleteAccount() async {
    await _repository.deleteAccount();
    await _invalidateSession();
  }
}
