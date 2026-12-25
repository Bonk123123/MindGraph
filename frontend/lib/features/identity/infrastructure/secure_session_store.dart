import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../application/identity_failure.dart';
import '../domain/identity_repository.dart';
import '../domain/session_tokens.dart';

final class SecureSessionStore implements SessionStore {
  const SecureSessionStore(this._storage);

  static const storageKey = 'mindgraph.identity.session.v1';
  static const _signedOutRecord = '{"signed_out":true}';

  final FlutterSecureStorage _storage;

  @override
  Future<SessionTokens?> read() async {
    try {
      final value = await _storage.read(key: storageKey);
      if (value == null || value == _signedOutRecord) return null;
      try {
        return switch (jsonDecode(value)) {
          {
            'access_token': final String access,
            'refresh_token': final String refresh,
            'access_expires_at': final String expiry,
          } => SessionTokens(
            accessToken: access,
            refreshToken: refresh,
            accessExpiresAt: DateTime.parse(expiry),
          ),
          _ => throw const FormatException('Invalid stored session'),
        };
      } on FormatException {
        await clear();
        return null;
      }
    } catch (_) {
      throw IdentityFailure.storageUnavailable;
    }
  }

  @override
  Future<void> write(SessionTokens tokens) async {
    try {
      final record = jsonEncode({
        'access_token': tokens.accessToken,
        'refresh_token': tokens.refreshToken,
        'access_expires_at': tokens.accessExpiresAt.toUtc().toIso8601String(),
      });
      await _writeRecord(record);
    } catch (_) {
      throw IdentityFailure.storageUnavailable;
    }
  }

  @override
  Future<void> clear() async {
    try {
      await _storage.delete(key: storageKey);
      if (await _storage.read(key: storageKey) == null) return;
    } catch (_) {
      // Try replacing the pair if deletion could not be confirmed.
    }
    try {
      await _writeRecord(_signedOutRecord);
    } catch (_) {
      throw IdentityFailure.storageUnavailable;
    }
  }

  Future<void> _writeRecord(String record) async {
    await _storage.write(key: storageKey, value: record);
    if (await _storage.read(key: storageKey) != record) {
      throw IdentityFailure.storageUnavailable;
    }
  }
}
