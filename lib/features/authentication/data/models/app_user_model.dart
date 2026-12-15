import '../../../../shared/enums/user_role.dart';
import '../../domain/entities/app_user.dart';

class AppUserModel extends AppUser {
  const AppUserModel({
    required super.id,
    required super.fullName,
    required super.phone,
    required super.role,
    super.apartmentId,
    super.buildingId,
    super.buildingName,
    super.inviteCode,
    super.memberStatus,
    super.unitLabel,
  });

  factory AppUserModel.fromJson(Map<String, dynamic> json) {
    return AppUserModel(
      id: json['id'] as String,
      fullName: json['full_name'] as String? ?? '',
      phone: json['phone'] as String? ?? '',
      role: UserRole.fromDbValue(json['role'] as String? ?? 'resident'),
      apartmentId: json['apartment_id'] as String?,
      buildingId: json['building_id'] as String?,
      buildingName: json['building_name'] as String?,
      inviteCode: json['invite_code'] as String?,
      memberStatus: json['member_status'] as String?,
      unitLabel: json['unit_label'] as String?,
    );
  }
}
