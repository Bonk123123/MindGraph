import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mindgraph/features/identity/domain/session_tokens.dart';
import 'package:mindgraph/features/identity/infrastructure/secure_session_store.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'iOS Keychain restores the rotated session and clears it',
    (tester) async {
      // Use a separate Keychain service so the test cannot alter an app session.
      const options = IOSOptions(accountName: 'mindgraph.identity.integration');
      final writer = SecureSessionStore(
        FlutterSecureStorage(iOptions: options),
      );
      addTearDown(writer.clear);

      final expiry = DateTime.utc(2030, 1, 1);
      await writer.write(
        SessionTokens(
          accessToken: 'access-original',
          refreshToken: 'refresh-original',
          accessExpiresAt: expiry,
        ),
      );
      final rotated = SessionTokens(
        accessToken: 'access-rotated',
        refreshToken: 'refresh-rotated',
        accessExpiresAt: expiry.add(const Duration(minutes: 5)),
      );
      await writer.write(rotated);

      final reader = SecureSessionStore(
        FlutterSecureStorage(iOptions: options),
      );
      final restored = await reader.read();
      expect(restored?.accessToken, rotated.accessToken);
      expect(restored?.refreshToken, rotated.refreshToken);
      expect(restored?.accessExpiresAt, rotated.accessExpiresAt);

      await writer.clear();
      expect(await reader.read(), isNull);
    },
    skip: !Platform.isIOS,
  );
}
