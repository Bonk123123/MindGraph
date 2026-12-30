import '../../../core/network/dio_client.dart';

typedef ProfileRequest =
    Future<Object?> Function(
      HttpMethod method,
      String path, {
      Map<String, Object?>? body,
    });

final class ProfileDataSource {
  const ProfileDataSource(this._request);

  final ProfileRequest _request;
  static const _me = '/users/me';
  static const _settings = '$_me/settings';

  Future<Object?> getProfile() => _request(HttpMethod.get, _me);
  Future<Object?> getSettings() => _request(HttpMethod.get, _settings);

  Future<Object?> updateProfile(Map<String, Object?> body) =>
      _request(HttpMethod.patch, _me, body: body);

  Future<Object?> updateSettings(Map<String, Object?> body) =>
      _request(HttpMethod.patch, _settings, body: body);

  Future<void> changePassword(Map<String, Object?> body) async {
    await _request(HttpMethod.put, '$_me/password', body: body);
  }

  Future<void> deleteAccount() async {
    await _request(HttpMethod.delete, _me);
  }
}
