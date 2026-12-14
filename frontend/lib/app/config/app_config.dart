abstract final class AppConfig {
  /// Set with `--dart-define=API_BASE_URL=<url>`. An empty value uses the page
  /// origin on web. Native requests require an explicitly configured origin.
  /// Remote origins require HTTPS. For local development, HTTP is allowed on
  /// loopback and on the Android emulator host alias (10.0.2.2) in debug builds.
  static const apiBaseUrl = String.fromEnvironment('API_BASE_URL');
}
