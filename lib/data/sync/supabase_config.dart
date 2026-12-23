import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Compile-time Supabase configuration injected strictly via `--dart-define`.
/// NEVER hardcodes URLs or API keys in source control.
class SupabaseConfig {
  SupabaseConfig._();

  static const String url = String.fromEnvironment('SUPABASE_URL');
  static const String anonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  static bool _initialized = false;

  /// True only when both `SUPABASE_URL` and `SUPABASE_ANON_KEY` were provided
  /// via `--dart-define` at build/run time.
  static bool get isConfigured => url.trim().isNotEmpty && anonKey.trim().isNotEmpty;

  static bool get isInitialized => _initialized;

  /// Initializes `supabase_flutter` safely when configured.
  /// Returns `false` in offline local-only builds without throwing.
  static Future<bool> initializeIfConfigured() async {
    if (!isConfigured) return false;
    if (_initialized) return true;
    try {
      await Supabase.initialize(
        url: url.trim(),
        publishableKey: anonKey.trim(),
      );
      _initialized = true;
      return true;
    } catch (e) {
      debugPrint('Supabase initialization skipped: $e');
      return false;
    }
  }
}
