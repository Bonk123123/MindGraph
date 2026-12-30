import 'account_changes.dart';
import 'profile.dart';

abstract interface class ProfileRepository {
  Future<Profile> getProfile();
  Future<AccountSettings> getSettings();
  Future<Profile> updateProfile(ProfileChanges changes);
  Future<AccountSettings> updateSettings(SettingsChanges changes);
  Future<void> changePassword(PasswordChange change);
  Future<void> deleteAccount();
}
