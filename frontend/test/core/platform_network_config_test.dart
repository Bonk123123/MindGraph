@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Android main manifest grants Internet access to release builds', () {
    final manifest = _readXml('android/app/src/main/AndroidManifest.xml');
    final internetPermission = RegExp(
      r'<uses-permission(?=\s)[^>]*\sandroid:name\s*=\s*'
      r'''["']android\.permission\.INTERNET["']''',
    );

    expect(internetPermission.hasMatch(manifest), isTrue);
  });

  for (final configuration in ['DebugProfile', 'Release']) {
    test('macOS $configuration entitlements grant outbound network access', () {
      final entitlements = _readXml(
        'macos/Runner/$configuration.entitlements',
      );

      final networkClientEnabled = RegExp(
        r'<key>com\.apple\.security\.network\.client</key>\s*<true\s*/>',
      );

      expect(networkClientEnabled.hasMatch(entitlements), isTrue);
    });
  }
}

String _readXml(String path) =>
    File(path).readAsStringSync().replaceAll(RegExp(r'<!--[\s\S]*?-->'), '');
