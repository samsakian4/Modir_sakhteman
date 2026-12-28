import 'package:dartz/dartz.dart';

import '../../../../core/errors/failures.dart';
import '../../domain/entities/app_user.dart';
import '../../domain/repositories/auth_repository.dart';
import '../datasources/auth_remote_datasource.dart';

class AuthRepositoryImpl implements AuthRepository {
  const AuthRepositoryImpl(this._remote);
  final AuthRemoteDataSource _remote;

  Future<Either<Failure, T>> _guard<T>(Future<T> Function() body) async {
    try {
      return Right(await body());
    } catch (e) {
      return Left(mapExceptionToFailure(e));
    }
  }

  @override
  Future<Either<Failure, AppUser>> login({required String email, required String password}) => _guard(() => _remote.login(email: email, password: password));

  @override
  Future<Either<Failure, AppUser?>> signUp({required String fullName, required String phone, required String email, required String password}) =>
      _guard(() => _remote.signUp(fullName: fullName, phone: phone, email: email, password: password));

  @override
  Future<Either<Failure, void>> resendConfirmation(String email) => _guard(() => _remote.resendConfirmation(email));

  @override
  Future<Either<Failure, void>> logout() => _guard(() => _remote.logout());

  @override
  Future<Either<Failure, AppUser?>> getCurrentUser() => _guard(() => _remote.getCurrentUser());

  @override
  Future<Either<Failure, void>> sendPasswordReset(String email) => _guard(() => _remote.sendPasswordReset(email));

  @override
  Future<Either<Failure, void>> verifyRecoveryCode({required String email, required String code}) => _guard(() => _remote.verifyRecoveryCode(email: email, code: code));

  @override
  Future<Either<Failure, void>> updatePassword(String newPassword) => _guard(() => _remote.updatePassword(newPassword));
}
