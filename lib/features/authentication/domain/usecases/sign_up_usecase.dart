import 'package:dartz/dartz.dart';

import '../../../../core/errors/failures.dart';
import '../entities/app_user.dart';
import '../repositories/auth_repository.dart';

class SignUpUseCase {
  const SignUpUseCase(this._repository);
  final AuthRepository _repository;
  Future<Either<Failure, AppUser?>> call({required String fullName, required String phone, required String email, required String password}) =>
      _repository.signUp(fullName: fullName, phone: phone, email: email, password: password);
}
