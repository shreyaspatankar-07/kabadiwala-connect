/// Centralized Application Configuration.
///
/// Injects compile-time environment variables passed via `--dart-define`.
/// Production build command:
/// `flutter build apk --dart-define=API_BASE_URL=https://kabadiwala-backend-j5br.onrender.com/api/v1 --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...`
class AppConfig {
  AppConfig._();

  /// Primary API Base URL injected at compile time.
  /// Defaults to the live Render deployment so the app works without --dart-define.
  static const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://kabadiwala-backend-j5br.onrender.com/api/v1',
  );

  /// Supabase project URL & anonymous key injected via `--dart-define`.
  static const String supabaseUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: '',
  );
  static const String supabaseAnonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
    defaultValue: '',
  );

  static bool get isSupabaseConfigured =>
      supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;

  /// Returns true if targeting a live HTTPS production endpoint
  static bool get isProduction => apiBaseUrl.startsWith('https://');

  /// Candidate URLs to probe in development/emulator mode.
  /// In production, only the injected `apiBaseUrl` is queried to prevent network leakage.
  static List<String> get candidateUrls {
    if (isProduction) {
      return [apiBaseUrl];
    }
    return [
      apiBaseUrl,
      'http://10.0.2.2:8000/api/v1',
      'http://localhost:8000/api/v1',
      'http://127.0.0.1:8000/api/v1',
    ];
  }
}
