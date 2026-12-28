import 'package:dartz/dartz.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:hive_flutter/hive_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthChangeEvent;

import '../../../../core/constants/app_constants.dart';
import '../../../../core/errors/failures.dart';
import '../../../../core/services/supabase_service.dart';
import '../../data/datasources/auth_remote_datasource.dart';
import '../../data/repositories/auth_repository_impl.dart';
import '../../domain/entities/app_user.dart';
import '../../domain/repositories/auth_repository.dart';
import '../../domain/usecases/get_current_user_usecase.dart';
import '../../domain/usecases/login_usecase.dart';
import '../../domain/usecases/logout_usecase.dart';
import '../../domain/usecases/sign_up_usecase.dart';
import 'auth_state.dart';

final Provider<AuthRemoteDataSource> authRemoteDataSourceProvider = Provider<AuthRemoteDataSource>((ref) => AuthRemoteDataSourceImpl(SupabaseService.client));
final Provider<AuthRepository> authRepositoryProvider = Provider<AuthRepository>((ref) => AuthRepositoryImpl(ref.watch(authRemoteDataSourceProvider)));
final Provider<LoginUseCase> loginUseCaseProvider = Provider<LoginUseCase>((ref) => LoginUseCase(ref.watch(authRepositoryProvider)));
final Provider<SignUpUseCase> signUpUseCaseProvider = Provider<SignUpUseCase>((ref) => SignUpUseCase(ref.watch(authRepositoryProvider)));
final Provider<LogoutUseCase> logoutUseCaseProvider = Provider<LogoutUseCase>((ref) => LogoutUseCase(ref.watch(authRepositoryProvider)));
final Provider<GetCurrentUserUseCase> getCurrentUserUseCaseProvider = Provider<GetCurrentUserUseCase>((ref) => GetCurrentUserUseCase(ref.watch(authRepositoryProvider)));

enum SignUpResult { signedIn, confirmEmail, failed }

class AuthNotifier extends Notifier<AuthState> {
  @override
  AuthState build() {
    final sub = SupabaseService.auth.onAuthStateChange.listen((_) => _restoreSession());
    ref.onDispose(sub.cancel);
    Future.microtask(_restoreSession);
    return const AuthInitial();
  }

  GetCurrentUserUseCase get _getCurrentUser => ref.read(getCurrentUserUseCaseProvider);
  LoginUseCase get _login => ref.read(loginUseCaseProvider);
  SignUpUseCase get _signUp => ref.read(signUpUseCaseProvider);
  LogoutUseCase get _logout => ref.read(logoutUseCaseProvider);

  Future<void> _restoreSession() async {
    final Either<Failure, AppUser?> result = await _getCurrentUser();
    state = result.fold(
      // A transient failure (offline, 5xx) must not kick a signed-in user out.
      (failure) => state is AuthAuthenticated ? state : AuthUnauthenticated(errorMessage: failure.message),
      (user) => _stateForUser(user),
    );
  }

  Future<bool> login({required String email, required String password}) async {
    state = const AuthLoading();
    final Either<Failure, AppUser> result = await _login(email: email, password: password);
    return result.fold(
      (failure) {
        state = AuthUnauthenticated(errorMessage: failure.message);
        return false;
      },
      (user) {
        state = _authenticated(user);
        return true;
      },
    );
  }

  Future<SignUpResult> signUp({required String fullName, required String phone, required String email, required String password}) async {
    state = const AuthLoading();
    final Either<Failure, AppUser?> result = await _signUp(fullName: fullName, phone: phone, email: email, password: password);
    return result.fold(
      (failure) {
        state = AuthUnauthenticated(errorMessage: failure.message);
        return SignUpResult.failed;
      },
      (user) {
        if (user == null) {
          state = const AuthUnauthenticated();
          return SignUpResult.confirmEmail;
        }
        state = _authenticated(user);
        return SignUpResult.signedIn;
      },
    );
  }

  AuthRepository get _repo => ref.read(authRepositoryProvider);

  /// Each returns null on success, or a Persian error message.
  Future<String?> resendConfirmation(String email) async => (await _repo.resendConfirmation(email)).fold((f) => f.message, (_) => null);
  Future<String?> sendPasswordReset(String email) async => (await _repo.sendPasswordReset(email)).fold((f) => f.message, (_) => null);
  Future<String?> verifyRecoveryCode({required String email, required String code}) async => (await _repo.verifyRecoveryCode(email: email, code: code)).fold((f) => f.message, (_) => null);
  Future<String?> updatePassword(String newPassword) async => (await _repo.updatePassword(newPassword)).fold((f) => f.message, (_) => null);

  /// Re-reads profile + membership (after create/join/approve, or while waiting for approval).
  Future<void> refreshProfile() async {
    final Either<Failure, AppUser?> result = await _getCurrentUser();
    result.fold((_) {}, (user) {
      if (user != null) state = _authenticated(user);
    });
  }

  AuthAuthenticated _authenticated(AppUser user) => AuthAuthenticated(
        userId: user.id,
        fullName: user.fullName,
        role: user.role,
        apartmentId: user.apartmentId,
        buildingId: user.buildingId,
        buildingName: user.buildingName,
        inviteCode: user.inviteCode,
        memberStatus: user.memberStatus,
        unitLabel: user.unitLabel,
      );

  Future<void> logout() async {
    await _logout();
    await _clearLocalCaches();
    state = const AuthUnauthenticated();
  }

  Future<void> _clearLocalCaches() async {
    for (final String box in [AppConstants.hiveDashboardBox, AppConstants.hiveApartmentsBox, AppConstants.hivePaymentsBox, AppConstants.hiveExpensesBox, AppConstants.hiveGoalsBox]) {
      try {
        if (Hive.isBoxOpen(box)) await Hive.box<Map>(box).clear();
      } catch (_) {}
    }
  }

  AuthState _stateForUser(AppUser? user) {
    if (user == null) return const AuthUnauthenticated();
    return _authenticated(user);
  }
}

final NotifierProvider<AuthNotifier, AuthState> authProvider = NotifierProvider<AuthNotifier, AuthState>(AuthNotifier.new);

final Provider<bool?> isAuthenticatedProvider = Provider<bool?>((ref) {
  final AuthState state = ref.watch(authProvider);
  return switch (state) {
    AuthInitial() || AuthLoading() => null,
    AuthAuthenticated() => true,
    AuthUnauthenticated() => false,
  };
});

/// True while the user must choose a new password (opened a recovery link / verified a code).
class RecoveryNotifier extends Notifier<bool> {
  @override
  bool build() {
    final sub = SupabaseService.auth.onAuthStateChange.listen((data) {
      if (data.event == AuthChangeEvent.passwordRecovery) state = true;
    });
    ref.onDispose(sub.cancel);
    return SupabaseService.openedFromRecoveryLink;
  }

  void set(bool value) => state = value;
}

final NotifierProvider<RecoveryNotifier, bool> recoveryProvider = NotifierProvider<RecoveryNotifier, bool>(RecoveryNotifier.new);
