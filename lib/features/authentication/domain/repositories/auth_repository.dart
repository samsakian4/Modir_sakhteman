import 'package:dartz/dartz.dart';

import '../../../../core/errors/failures.dart';
import '../entities/app_user.dart';

abstract class AuthRepository {
  Future<Either<Failure, AppUser>> login({required String email, required String password});

  /// Right(null) = confirmation e-mail sent (account not usable until confirmed).
  Future<Either<Failure, AppUser?>> signUp({required String fullName, required String phone, required String email, required String password});
  Future<Either<Failure, void>> resendConfirmation(String email);
  Future<Either<Failure, void>> logout();
  Future<Either<Failure, AppUser?>> getCurrentUser();
  Future<Either<Failure, void>> sendPasswordReset(String email);
  Future<Either<Failure, void>> verifyRecoveryCode({required String email, required String code});
  Future<Either<Failure, void>> updatePassword(String newPassword);
}
