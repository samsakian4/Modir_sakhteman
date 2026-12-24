import 'package:supabase_flutter/supabase_flutter.dart' hide AuthException;
import 'package:supabase_flutter/supabase_flutter.dart' as supa show AuthException;

import '../../../../core/constants/app_constants.dart';
import '../../../../core/constants/supabase_constants.dart';
import '../../../../core/errors/exceptions.dart';
import '../models/app_user_model.dart';

abstract class AuthRemoteDataSource {
  Future<AppUserModel> login({required String phone, required String password});
  Future<AppUserModel> signUp({required String fullName, required String phone, required String password});
  Future<void> logout();
  Future<AppUserModel?> getCurrentUser();
}

class AuthRemoteDataSourceImpl implements AuthRemoteDataSource {
  AuthRemoteDataSourceImpl(this._client);
  final SupabaseClient _client;

  String _emailForPhone(String phone) => '$phone@${AppConstants.authEmailDomain}';

  @override
  Future<AppUserModel> login({required String phone, required String password}) async {
    try {
      final AuthResponse response = await _client.auth.signInWithPassword(email: _emailForPhone(phone), password: password);
      final User? authUser = response.user;
      if (authUser == null) throw const AuthException();
      return await _fetchProfile(authUser.id);
    } on supa.AuthException {
      throw const AuthException();
    } on AppException {
      rethrow;
    } catch (e) {
      throw _classifyUnknownError(e);
    }
  }

  @override
  Future<AppUserModel> signUp({required String fullName, required String phone, required String password}) async {
    try {
      final AuthResponse response = await _client.auth.signUp(
        email: _emailForPhone(phone),
        password: password,
        data: {'full_name': fullName, 'phone': phone},
      );
      final User? authUser = response.user;
      if (authUser == null) throw const ServerException('ثبت‌نام انجام نشد.');
      if (response.session == null) {
        // Supabase returns a user without session for an already-registered email
        // (or when "Confirm email" is still enabled on the project).
        throw const ServerException('این شماره قبلاً ثبت‌نام کرده است؛ وارد شوید. (یا تأیید ایمیل در Supabase فعال است)');
      }
      return await _fetchProfile(authUser.id);
    } on supa.AuthException catch (e) {
      final String m = e.message.toLowerCase();
      final int? code = int.tryParse(e.statusCode ?? '');
      if (m.contains('decode') || m.contains('unexpected') || m.contains('database error') || (code != null && code >= 500)) {
        // The server answered with a non-JSON / 5xx error. The account may still have been
        // created (profile trigger / mail step failed afterwards), so try signing in.
        try {
          final AuthResponse r = await _client.auth.signInWithPassword(email: _emailForPhone(phone), password: password);
          if (r.user != null) return await _fetchProfile(r.user!.id);
        } catch (_) {}
        throw const ServerException('پاسخ نامعتبر از سرور. در Supabase تأیید ایمیل (Confirm email) را خاموش و اسکریپت SQL را اجرا کنید؛ سپس دوباره تلاش کنید.');
      }
      if (m.contains('already') || m.contains('registered')) throw const ServerException('این شماره قبلاً ثبت‌نام کرده است؛ وارد شوید.');
      if (m.contains('password')) throw const ServerException('رمز عبور باید حداقل ۶ کاراکتر باشد.');
      throw ServerException(e.message);
    } on AppException {
      rethrow;
    } catch (e) {
      throw _classifyUnknownError(e);
    }
  }

  @override
  Future<void> logout() async {
    try {
      await _client.auth.signOut();
    } catch (e) {
      throw _classifyUnknownError(e);
    }
  }

  @override
  Future<AppUserModel?> getCurrentUser() async {
    final User? authUser = _client.auth.currentUser;
    if (authUser == null) return null;
    try {
      return await _fetchProfile(authUser.id);
    } on ServerException {
      await _client.auth.signOut();
      return null;
    }
  }

  Future<AppUserModel> _fetchProfile(String userId) async {
    try {
      final Map<String, dynamic>? row = await _client.from(SupabaseTables.users).select().eq('id', userId).maybeSingle();
      if (row == null) throw const ServerException('پروفایل کاربر یافت نشد.');
      return AppUserModel.fromJson(row);
    } on AppException {
      rethrow;
    } catch (e) {
      throw _classifyUnknownError(e);
    }
  }

  AppException _classifyUnknownError(Object error) {
    final String text = error.toString().toLowerCase();
    if (text.contains('socket') || text.contains('network') || text.contains('connection') || text.contains('timeout') || text.contains('failed to fetch') || text.contains('clientexception')) return const NetworkException();
    return ServerException(error.toString());
  }
}
