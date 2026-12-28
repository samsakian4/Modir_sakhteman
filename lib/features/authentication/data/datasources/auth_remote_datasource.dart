import 'package:supabase_flutter/supabase_flutter.dart' hide AuthException;
import 'package:supabase_flutter/supabase_flutter.dart' as supa show AuthException;

import '../../../../core/constants/app_constants.dart';
import '../../../../core/constants/supabase_constants.dart';
import '../../../../core/errors/exceptions.dart';
import '../models/app_user_model.dart';

abstract class AuthRemoteDataSource {
  Future<AppUserModel> login({required String email, required String password});

  /// Returns null when a confirmation e-mail was sent (account not yet usable).
  Future<AppUserModel?> signUp({required String fullName, required String phone, required String email, required String password});
  Future<void> resendConfirmation(String email);
  Future<void> logout();
  Future<AppUserModel?> getCurrentUser();
  Future<void> sendPasswordReset(String email);
  Future<void> verifyRecoveryCode({required String email, required String code});
  Future<void> updatePassword(String newPassword);
}

class AuthRemoteDataSourceImpl implements AuthRemoteDataSource {
  AuthRemoteDataSourceImpl(this._client);
  final SupabaseClient _client;

  String _norm(String email) => email.trim().toLowerCase();

  @override
  Future<AppUserModel> login({required String email, required String password}) async {
    try {
      final AuthResponse response = await _client.auth.signInWithPassword(email: _norm(email), password: password);
      final User? authUser = response.user;
      if (authUser == null) throw const AuthException();
      return await _fetchProfile(authUser.id);
    } on supa.AuthException catch (e) {
      if (e.message.toLowerCase().contains('not confirmed')) {
        throw const ServerException('ایمیل شما هنوز تأیید نشده است. لینک ایمیل تأیید را باز کنید (یا از صفحهٔ ثبت‌نام ارسال دوباره را بزنید).');
      }
      throw const AuthException();
    } on AppException {
      rethrow;
    } catch (e) {
      throw _classifyUnknownError(e);
    }
  }

  @override
  Future<AppUserModel?> signUp({required String fullName, required String phone, required String email, required String password}) async {
    try {
      final AuthResponse response = await _client.auth.signUp(
        email: _norm(email),
        password: password,
        data: {'full_name': fullName, 'phone': phone},
        emailRedirectTo: AppConstants.siteUrl,
      );
      final User? authUser = response.user;
      if (authUser == null) throw const ServerException('ثبت‌نام انجام نشد.');
      if (response.session == null) return null; // e-mail confirmation required
      return await _fetchProfile(authUser.id);
    } on supa.AuthException catch (e) {
      final String m = e.message.toLowerCase();
      final int? code = int.tryParse(e.statusCode ?? '');
      if (m.contains('decode') || m.contains('unexpected') || m.contains('database error') || (code != null && code >= 500)) {
        // Non-JSON / 5xx answer: the account may still have been created, so try signing in.
        try {
          final AuthResponse r = await _client.auth.signInWithPassword(email: _norm(email), password: password);
          if (r.user != null) return await _fetchProfile(r.user!.id);
        } catch (_) {}
        throw const ServerException('سرور موقتاً پاسخ نامعتبر داد (احتمالاً ارسال ایمیل). چند دقیقه بعد دوباره تلاش کنید.');
      }
      if (m.contains('already') || m.contains('registered')) throw const ServerException('این ایمیل قبلاً ثبت‌نام کرده است؛ وارد شوید.');
      if (m.contains('password')) throw const ServerException('رمز عبور باید حداقل ۶ کاراکتر باشد.');
      if (m.contains('rate') || m.contains('seconds')) throw const ServerException('درخواست‌ها زیاد است؛ چند دقیقه بعد دوباره تلاش کنید.');
      throw ServerException(e.message);
    } on AppException {
      rethrow;
    } catch (e) {
      throw _classifyUnknownError(e);
    }
  }

  @override
  Future<void> resendConfirmation(String email) async {
    try {
      await _client.auth.resend(type: OtpType.signup, email: _norm(email), emailRedirectTo: AppConstants.siteUrl);
    } on supa.AuthException catch (e) {
      final String m = e.message.toLowerCase();
      if (m.contains('rate') || m.contains('seconds')) throw const ServerException('درخواست‌ها زیاد است؛ چند دقیقه بعد دوباره تلاش کنید.');
      throw const ServerException('ارسال دوبارهٔ ایمیل ممکن نشد.');
    } catch (e) {
      throw _classifyUnknownError(e);
    }
  }

  @override
  Future<void> sendPasswordReset(String email) async {
    try {
      await _client.auth.resetPasswordForEmail(_norm(email), redirectTo: '${AppConstants.siteUrl}?reset=1');
    } on supa.AuthException catch (e) {
      final String m = e.message.toLowerCase();
      if (m.contains('rate') || m.contains('seconds')) throw const ServerException('درخواست‌ها زیاد است؛ چند دقیقه بعد دوباره تلاش کنید.');
      throw const ServerException('ارسال ایمیل بازیابی ممکن نشد. کمی بعد دوباره تلاش کنید.');
    } catch (e) {
      throw _classifyUnknownError(e);
    }
  }

  @override
  Future<void> verifyRecoveryCode({required String email, required String code}) async {
    try {
      await _client.auth.verifyOTP(email: _norm(email), token: code.trim(), type: OtpType.recovery);
    } on supa.AuthException {
      throw const ServerException('کد نامعتبر یا منقضی شده است.');
    } catch (e) {
      throw _classifyUnknownError(e);
    }
  }

  @override
  Future<void> updatePassword(String newPassword) async {
    try {
      await _client.auth.updateUser(UserAttributes(password: newPassword));
    } on supa.AuthException catch (e) {
      final String m = e.message.toLowerCase();
      if (m.contains('same')) throw const ServerException('رمز جدید باید با رمز قبلی متفاوت باشد.');
      if (m.contains('session') || m.contains('jwt') || m.contains('not logged')) throw const ServerException('نشست منقضی شده است؛ دوباره از «فراموشی رمز» شروع کنید.');
      throw ServerException(e.message);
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
