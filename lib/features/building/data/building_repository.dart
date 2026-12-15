import 'package:dartz/dartz.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/errors/failures.dart';
import '../../../core/services/supabase_service.dart';

class BuildingMember {
  const BuildingMember({
    required this.userId,
    required this.fullName,
    required this.phone,
    required this.role,
    required this.status,
    this.unitLabel,
    this.apartmentId,
  });
  final String userId;
  final String fullName;
  final String phone;
  final String role;
  final String status;
  final String? unitLabel;
  final String? apartmentId;

  bool get isPending => status == 'pending';
  bool get isAdmin => role == 'admin';

  factory BuildingMember.fromJson(Map<String, dynamic> j) => BuildingMember(
        userId: j['user_id'] as String,
        fullName: j['full_name'] as String? ?? '',
        phone: j['phone'] as String? ?? '',
        role: j['role'] as String? ?? 'resident',
        status: j['status'] as String? ?? 'pending',
        unitLabel: j['unit_label'] as String?,
        apartmentId: j['apartment_id'] as String?,
      );
}

/// All building / membership operations go through Postgres RPCs
/// (security definer functions) — the UI never touches tables directly.
class BuildingRepository {
  BuildingRepository(this._client);
  final SupabaseClient _client;

  Future<Either<Failure, T>> _guard<T>(Future<T> Function() body) async {
    try {
      return Right(await body());
    } on PostgrestException catch (e) {
      return Left(ServerFailure(e.message));
    } catch (e) {
      final String t = e.toString().toLowerCase();
      if (t.contains('socket') || t.contains('network') || t.contains('timeout') || t.contains('failed to fetch') || t.contains('clientexception')) {
        return const Left(NetworkFailure('اتصال اینترنت برقرار نیست.'));
      }
      return Left(UnknownFailure(e.toString()));
    }
  }

  Future<Either<Failure, void>> createBuilding(String name) => _guard(() async {
        await _client.rpc('create_building', params: {'p_name': name});
      });

  Future<Either<Failure, void>> joinBuilding({required String code, required String unit}) => _guard(() async {
        await _client.rpc('join_building', params: {'p_code': code, 'p_unit': unit});
      });

  Future<Either<Failure, void>> cancelJoinRequest() => _guard(() async {
        await _client.rpc('cancel_join_request');
      });

  Future<Either<Failure, void>> leaveBuilding() => _guard(() async {
        await _client.rpc('leave_building');
      });

  Future<Either<Failure, String>> regenerateInviteCode() => _guard(() async {
        final dynamic res = await _client.rpc('regenerate_invite_code');
        return res as String;
      });

  Future<Either<Failure, List<BuildingMember>>> listMembers() => _guard(() async {
        final dynamic res = await _client.rpc('list_building_members');
        return (res as List).map((e) => BuildingMember.fromJson(Map<String, dynamic>.from(e as Map))).toList();
      });

  Future<Either<Failure, void>> approveMember({required String userId, String? apartmentId}) => _guard(() async {
        await _client.rpc('approve_member', params: {'p_user_id': userId, 'p_apartment_id': apartmentId});
      });

  Future<Either<Failure, void>> rejectMember(String userId) => _guard(() async {
        await _client.rpc('reject_member', params: {'p_user_id': userId});
      });
}

final Provider<BuildingRepository> buildingRepositoryProvider = Provider<BuildingRepository>((ref) => BuildingRepository(SupabaseService.client));

final AutoDisposeFutureProvider<List<BuildingMember>> buildingMembersProvider = FutureProvider.autoDispose<List<BuildingMember>>((ref) async {
  final result = await ref.read(buildingRepositoryProvider).listMembers();
  return result.fold((f) => throw f, (l) => l);
});

/// Invite code captured from a /join/CODE link; survives sign-up / login.
class PendingInviteNotifier extends Notifier<String?> {
  @override
  String? build() => null;
  void set(String? code) => state = code;
}

final NotifierProvider<PendingInviteNotifier, String?> pendingInviteProvider = NotifierProvider<PendingInviteNotifier, String?>(PendingInviteNotifier.new);
