import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/constants/app_dimensions.dart';
import '../../../../core/errors/failures.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../apartments/presentation/providers/apartment_providers.dart';
import '../../../authentication/presentation/providers/auth_provider.dart';
import '../../../authentication/presentation/providers/auth_state.dart';
import '../../data/building_repository.dart';

/// Building management: invite link/code, pending join requests, members.
class BuildingPage extends ConsumerWidget {
  const BuildingPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AuthState auth = ref.watch(authProvider);
    if (auth is! AuthAuthenticated) return const Scaffold(body: SizedBox.shrink());
    final bool isAdmin = auth.role.isAdmin;
    final AsyncValue<List<BuildingMember>> members = isAdmin ? ref.watch(buildingMembersProvider) : const AsyncValue.data([]);

    return Scaffold(
      appBar: AppBar(title: Text(auth.buildingName ?? 'ساختمان')),
      body: ListView(
        padding: const EdgeInsets.all(AppDimensions.spaceM),
        children: [
          if (isAdmin && auth.inviteCode != null) _InviteCard(code: auth.inviteCode!, buildingName: auth.buildingName ?? ''),
          if (isAdmin) ...[
            const SizedBox(height: AppDimensions.spaceM),
            members.when(
              loading: () => const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
              error: (e, _) => Text(e is Failure ? e.message : '$e'),
              data: (list) {
                final pending = list.where((m) => m.isPending).toList();
                final active = list.where((m) => !m.isPending).toList();
                return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (pending.isNotEmpty) ...[
                    Text('درخواست‌های در انتظار تأیید', style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 8),
                    for (final m in pending) _PendingTile(member: m),
                    const SizedBox(height: AppDimensions.spaceM),
                  ],
                  Text('اعضا', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  for (final m in active)
                    ListTile(
                      leading: Icon(m.isAdmin ? Icons.shield_outlined : Icons.person_outline),
                      title: Text(m.fullName),
                      subtitle: Text('${m.phone}${m.unitLabel != null ? ' • ${m.unitLabel}' : ''}'),
                      trailing: m.isAdmin ? const Text('مدیر') : null,
                    ),
                ]);
              },
            ),
          ] else
            Card(child: Padding(padding: const EdgeInsets.all(16), child: Text('واحد شما: ${auth.unitLabel ?? '-'}'))),
          const SizedBox(height: AppDimensions.spaceL),
          OutlinedButton.icon(
            icon: const Icon(Icons.exit_to_app_rounded),
            label: const Text('خروج از ساختمان'),
            onPressed: () async {
              final bool ok = await showDialog<bool>(
                    context: context,
                    builder: (c) => AlertDialog(
                      title: const Text('خروج از ساختمان؟'),
                      content: const Text('دسترسی شما به اطلاعات این ساختمان قطع می‌شود.'),
                      actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('انصراف')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('خروج'))],
                    ),
                  ) ??
                  false;
              if (!ok || !context.mounted) return;
              final r = await ref.read(buildingRepositoryProvider).leaveBuilding();
              if (!context.mounted) return;
              r.fold((f) => AppSnackbar.error(context, f.message), (_) => ref.read(authProvider.notifier).refreshProfile());
            },
          ),
        ],
      ),
    );
  }
}

class _InviteCard extends ConsumerWidget {
  const _InviteCard({required this.code, required this.buildingName});
  final String code;
  final String buildingName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final String link = '${AppConstants.inviteBaseUrl}$code';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('دعوت ساکنین', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Center(child: SelectableText(code, textDirection: TextDirection.ltr, style: Theme.of(context).textTheme.headlineMedium?.copyWith(letterSpacing: 4))),
          const SizedBox(height: 4),
          SelectableText(link, textDirection: TextDirection.ltr, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.icon(
              icon: const Icon(Icons.share_outlined),
              label: const Text('ارسال لینک دعوت'),
              onPressed: () => Share.share('به ساختمان «$buildingName» در اپ صندوق شارژ بپیوندید:\n$link\n(کد دعوت: $code)'),
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.copy_rounded),
              label: const Text('کپی لینک'),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: link));
                if (context.mounted) AppSnackbar.success(context, 'لینک کپی شد.');
              },
            ),
            TextButton.icon(
              icon: const Icon(Icons.autorenew_rounded),
              label: const Text('کد جدید'),
              onPressed: () async {
                final r = await ref.read(buildingRepositoryProvider).regenerateInviteCode();
                if (!context.mounted) return;
                r.fold((f) => AppSnackbar.error(context, f.message), (_) {
                  ref.read(authProvider.notifier).refreshProfile();
                  AppSnackbar.info(context, 'کد دعوت قبلی از کار افتاد.');
                });
              },
            ),
          ]),
        ]),
      ),
    );
  }
}

class _PendingTile extends ConsumerWidget {
  const _PendingTile({required this.member});
  final BuildingMember member;

  Future<void> _approve(BuildContext context, WidgetRef ref) async {
    final apartments = ref.read(apartmentListProvider).valueOrNull ?? const [];
    String? selected;
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setState) => AlertDialog(
          title: Text('تأیید ${member.fullName}'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('واحد معرفی‌شده: ${member.unitLabel ?? '-'}'),
            const SizedBox(height: 12),
            DropdownButtonFormField<String?>(
              value: selected,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'اتصال به واحد ثبت‌شده (اختیاری)'),
              items: [
                const DropdownMenuItem<String?>(value: null, child: Text('بدون اتصال')),
                for (final s in apartments) DropdownMenuItem<String?>(value: s.apartment.id, child: Text('واحد ${s.apartment.unitNumber} - ${s.apartment.ownerName}')),
              ],
              onChanged: (v) => setState(() => selected = v),
            ),
          ]),
          actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('انصراف')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('تأیید'))],
        ),
      ),
    );
    if (ok != true || !context.mounted) return;
    final r = await ref.read(buildingRepositoryProvider).approveMember(userId: member.userId, apartmentId: selected);
    if (!context.mounted) return;
    r.fold((f) => AppSnackbar.error(context, f.message), (_) {
      ref.invalidate(buildingMembersProvider);
      AppSnackbar.success(context, 'عضو تأیید شد.');
    });
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Card(
      child: ListTile(
        title: Text(member.fullName),
        subtitle: Text('${member.phone} • واحد: ${member.unitLabel ?? '-'}'),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          IconButton(icon: const Icon(Icons.check_circle_outline), color: Colors.green, tooltip: 'تأیید', onPressed: () => _approve(context, ref)),
          IconButton(
            icon: const Icon(Icons.cancel_outlined),
            color: Theme.of(context).colorScheme.error,
            tooltip: 'رد',
            onPressed: () async {
              final r = await ref.read(buildingRepositoryProvider).rejectMember(member.userId);
              if (!context.mounted) return;
              r.fold((f) => AppSnackbar.error(context, f.message), (_) => ref.invalidate(buildingMembersProvider));
            },
          ),
        ]),
      ),
    );
  }
}
