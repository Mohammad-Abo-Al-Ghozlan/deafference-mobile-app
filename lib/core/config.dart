/// Build-time configuration and the app's fixed limits.
///
/// Values that differ per build come from `--dart-define`, never from a file shipped in the app:
///
///   flutter run --dart-define=DFX_API_BASE=https://deafference.example
///
/// Without DFX_API_BASE the app never touches the network: it runs on the bundled prototype
/// library and the last release it already has.
class AppConfig {
  const AppConfig({
    required this.apiBase,
    this.signLanguage = 'ASL',
  });

  /// Reads the `--dart-define` values. An invalid DFX_API_BASE (not https, or with a path, query
  /// or credentials) disables updates rather than failing at runtime.
  factory AppConfig.fromEnvironment() {
    const base = String.fromEnvironment('DFX_API_BASE');
    const language = String.fromEnvironment('DFX_SIGN_LANGUAGE', defaultValue: 'ASL');
    return AppConfig(apiBase: parseApiBase(base), signLanguage: language);
  }

  /// Origin of the public release API, or null when updates are not configured.
  final Uri? apiBase;

  /// Sign language of the release channel (the web's SIGN_LANGUAGES: ASL, ArSL, JSL).
  final String signLanguage;

  bool get updatesConfigured => apiBase != null;

  /// Keep in sync with `version:` in pubspec.yaml (test/app_config_test.dart checks it).
  static const String appVersion = '0.1.0+1';

  /// Player protocol this app speaks (player/src/protocol.ts PROTOCOL_VERSION).
  static const int playerProtocol = 1;

  static const int maxManifestBytes = 2 * 1024 * 1024;
  static const int maxPointerBytes = 64 * 1024;
  static const int maxClipBytes = 500 * 1024;
  static const int maxInputChars = 500;

  static const Duration updateInterval = Duration(hours: 24);
  static const Duration requestTimeout = Duration(seconds: 20);
  static const Duration heartbeatTimeout = Duration(seconds: 6);
  static const Duration playerStartTimeout = Duration(seconds: 25);

  /// https origin only: no path, query, fragment or user info.
  static Uri? parseApiBase(String raw) {
    final value = raw.trim();
    if (value.isEmpty) return null;
    final uri = Uri.tryParse(value);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return null;
    if (uri.userInfo.isNotEmpty || uri.hasQuery || uri.hasFragment) return null;
    if (uri.path.isNotEmpty && uri.path != '/') return null;
    return Uri(scheme: 'https', host: uri.host, port: uri.hasPort ? uri.port : null);
  }
}
