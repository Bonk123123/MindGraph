import '../../../core/errors/failure.dart';
import '../application/profile_failure.dart';
import '../domain/account_changes.dart';
import '../domain/profile.dart';
import '../domain/profile_repository.dart';
import 'profile_data_source.dart';
import 'profile_dtos.dart';

final class RemoteProfileRepository implements ProfileRepository {
  const RemoteProfileRepository(this._source);

  final ProfileDataSource _source;

  @override
  Future<Profile> getProfile() => _translate(
    () async => ProfileDto(await _source.getProfile()).toDomain(),
  );

  @override
  Future<AccountSettings> getSettings() => _translate(
    () async => SettingsDto(await _source.getSettings()).toDomain(),
  );

  @override
  Future<Profile> updateProfile(ProfileChanges changes) => _translate(
    () async => ProfileDto(
      await _source.updateProfile(profilePatchBody(changes)),
    ).toDomain(),
    conflict: ProfileFailure.emailTaken,
  );

  @override
  Future<AccountSettings> updateSettings(SettingsChanges changes) => _translate(
    () async => SettingsDto(
      await _source.updateSettings(settingsPatchBody(changes)),
    ).toDomain(),
  );

  @override
  Future<void> changePassword(PasswordChange change) => _translate(
    () => _source.changePassword(passwordBody(change)),
    forbidden: ProfileFailure.wrongPassword,
    conflict: ProfileFailure.passwordChanged,
  );

  @override
  Future<void> deleteAccount() => _translate(_source.deleteAccount);

  Future<T> _translate<T>(
    Future<T> Function() action, {
    ProfileFailure conflict = ProfileFailure.unavailable,
    ProfileFailure forbidden = ProfileFailure.unavailable,
  }) async {
    try {
      return await action();
    } on Failure catch (failure) {
      throw switch (failure) {
        Failure.invalidRequest => ProfileFailure.invalidInput,
        Failure.conflict => conflict,
        Failure.forbidden => forbidden,
        _ => ProfileFailure.unavailable,
      };
    } on FormatException {
      throw ProfileFailure.unavailable;
    } on TypeError {
      throw ProfileFailure.unavailable;
    }
  }
}
