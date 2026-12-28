import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

abstract class SupabaseService {
  SupabaseService._();

  /// True when the app was opened from a password-recovery e-mail link
  /// (the link returns to `<site>/?reset=1&code=...`). Must be read BEFORE
  /// Supabase.initialize consumes the URL.
  static bool openedFromRecoveryLink = false;

  static Future<void> initialize() async {
    final Uri entry = Uri.base;
    openedFromRecoveryLink = entry.queryParameters['reset'] == '1' || entry.fragment.contains('type=recovery');
    await Supabase.initialize(url: dotenv.env['SUPABASE_URL'] ?? '', anonKey: dotenv.env['SUPABASE_ANON_KEY'] ?? '');
  }

  static SupabaseClient get client => Supabase.instance.client;
  static GoTrueClient get auth => client.auth;
  static User? get currentAuthUser => auth.currentUser;
}
