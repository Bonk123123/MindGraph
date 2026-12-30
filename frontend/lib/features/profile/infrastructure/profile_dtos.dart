import '../domain/account_changes.dart';
import '../domain/profile.dart';

final class ProfileDto {
  ProfileDto(Object? json) : _json = json as Map<String, Object?>;

  final Map<String, Object?> _json;

  Profile toDomain() => Profile(
    id: _json['id'] as String,
    username: _json['username'] as String,
    email: _json['email'] as String,
    createdAt: DateTime.parse(_json['created_at'] as String),
    updatedAt: DateTime.parse(_json['updated_at'] as String),
  );
}

final class SettingsDto {
  SettingsDto(Object? json) : _json = json as Map<String, Object?>;

  final Map<String, Object?> _json;

  AccountSettings toDomain() => AccountSettings(
    userId: _json['user_id'] as String,
    language: _json['language'] as String,
    timezone: _json['timezone'] as String,
    createdAt: DateTime.parse(_json['created_at'] as String),
    updatedAt: DateTime.parse(_json['updated_at'] as String),
  );
}

Map<String, Object?> profilePatchBody(ProfileChanges changes) => {
  if (changes.username case final username?) 'username': username,
  if (changes.email case final email?) 'email': email,
};

Map<String, Object?> settingsPatchBody(SettingsChanges changes) => {
  if (changes.language case final language?) 'language': language,
  if (changes.timezone case final timezone?) 'timezone': timezone,
};

Map<String, Object?> passwordBody(PasswordChange change) => {
  'current_password': change.current,
  'new_password': change.next,
};
