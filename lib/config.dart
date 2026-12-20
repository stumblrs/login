/// Values are injected at build time:
///   flutter run --dart-define-from-file=dart_defines.json
class AppConfig {
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
  static const reownProjectId = String.fromEnvironment('REOWN_PROJECT_ID');

  /// Must match the host / URL of the Site URL or a Redirect URL configured in
  /// Supabase (Authentication -> URL Configuration). Supabase validates both.
  static const siweDomain =
      String.fromEnvironment('SIWE_DOMAIN', defaultValue: 'example.com');
  static const siweUri =
      String.fromEnvironment('SIWE_URI', defaultValue: 'https://example.com');

  static const appName = 'Web3 Supabase App';
  static const siweStatement = 'Sign in to $appName';

  /// Deep link wallets use to return to the app. Register it in
  /// AndroidManifest.xml and Info.plist (see README).
  static const deepLinkScheme = 'web3supabase://';

  static void assertConfigured() {
    final missing = <String>[
      if (supabaseUrl.isEmpty) 'SUPABASE_URL',
      if (supabaseAnonKey.isEmpty) 'SUPABASE_ANON_KEY',
      if (reownProjectId.isEmpty) 'REOWN_PROJECT_ID',
    ];
    if (missing.isNotEmpty) {
      throw StateError(
        'Missing dart-defines: ${missing.join(', ')}. '
        'Run with --dart-define-from-file=dart_defines.json',
      );
    }
  }
}
