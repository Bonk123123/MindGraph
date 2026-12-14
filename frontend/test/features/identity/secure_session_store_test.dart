import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mindgraph/features/identity/infrastructure/secure_session_store.dart';

import 'fakes.dart';

void main() {
  const platformStorage = FlutterSecureStorage();
  const store = SecureSessionStore(platformStorage);

  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('writes and restores both credentials from one secure record', () async {
    await store.write(pair('old'));
    final rotated = pair('rotated');
    await store.write(rotated);

    final records = await platformStorage.readAll();
    expect(records.keys, [SecureSessionStore.storageKey]);
    expect(jsonDecode(records.values.single), {
      'access_token': rotated.accessToken,
      'refresh_token': rotated.refreshToken,
      'access_expires_at': rotated.accessExpiresAt.toIso8601String(),
    });
    final restored = await store.read();
    expect(restored?.accessToken, rotated.accessToken);
    expect(restored?.refreshToken, rotated.refreshToken);
    expect(restored?.accessExpiresAt, rotated.accessExpiresAt);

    await store.clear();
    expect(await store.read(), isNull);
  });

  test('clears a partially stored record instead of restoring it', () async {
    await platformStorage.write(
      key: SecureSessionStore.storageKey,
      value: '{"access_token":"incomplete"}',
    );

    expect(await store.read(), isNull);
    expect(await platformStorage.readAll(), isEmpty);
  });

  test('invalid stored expiry clears only the session record', () async {
    const unrelatedKey = 'another-feature';
    const unrelatedValue = 'another-value';
    await platformStorage.write(key: unrelatedKey, value: unrelatedValue);
    await platformStorage.write(
      key: SecureSessionStore.storageKey,
      value: jsonEncode({
        'access_token': 'access-test',
        'refresh_token': 'refresh-test',
        'access_expires_at': 'invalid',
      }),
    );

    expect(await store.read(), isNull);
    expect(await platformStorage.readAll(), {unrelatedKey: unrelatedValue});
  });
}
