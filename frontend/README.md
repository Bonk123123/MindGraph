# MindGraph Flutter frontend

Run the frontend checks with `frontend/` as the working directory. From the Git
root, run `cd frontend` first. The Flutter project directory contains both
`pubspec.yaml` and `test/`.

```text
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
```

The formatter check exits with a failure if any files need formatting. Use
`dart format lib test` to apply those changes.

The default test run uses the VM. Run the browser transport tests with Chrome
and the local Node.js fixture to verify the Fetch adapter.
Start the fixture from the Flutter project directory and leave it running
while the Chrome suite runs.

```text
node test/core/fixtures/browser_api.mjs
```

In another terminal, run the browser suite from the same directory.

```text
flutter test --platform chrome test/core/dio_client_browser_test.dart
```

See the [Flutter foundation guide](lib/shared/README.md) for API configuration,
feature composition, shared widgets, and localization.
