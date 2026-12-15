import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/app_dimensions.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../authentication/presentation/providers/auth_provider.dart';
import '../../../authentication/presentation/providers/auth_state.dart';
import '../../data/building_repository.dart';

/// Waiting screen: the member has requested to join and the manager has not approved yet.
class PendingPage extends ConsumerStatefulWidget {
  const PendingPage({super.key});
  @override
  ConsumerState<PendingPage> createState() => _PendingPageState();
}

class _PendingPageState extends ConsumerState<PendingPage> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 15), (_) => ref.read(authProvider.notifier).refreshProfile());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final AuthState auth = ref.watch(authProvider);
    final AuthAuthenticated? a = auth is AuthAuthenticated ? auth : null;
    return Scaffold(
      appBar: AppBar(
        title: const Text('در انتظار تأیید'),
        actions: [IconButton(icon: const Icon(Icons.logout_rounded), tooltip: 'خروج', onPressed: () => ref.read(authProvider.notifier).logout())],
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(AppDimensions.spaceL),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Icon(Icons.hourglass_top_rounded, size: 64),
              const SizedBox(height: AppDimensions.spaceM),
              Text('درخواست شما برای ساختمان «${a?.buildingName ?? ''}» (واحد: ${a?.unitLabel ?? '-'}) ارسال شده و منتظر تأیید مدیر ساختمان است.', textAlign: TextAlign.center),
              const SizedBox(height: AppDimensions.spaceL),
              FilledButton.icon(
                onPressed: () async {
                  await ref.read(authProvider.notifier).refreshProfile();
                },
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('بررسی دوباره'),
              ),
              TextButton(
                onPressed: () async {
                  final r = await ref.read(buildingRepositoryProvider).cancelJoinRequest();
                  if (!context.mounted) return;
                  r.fold((f) => AppSnackbar.error(context, f.message), (_) => ref.read(authProvider.notifier).refreshProfile());
                },
                child: const Text('لغو درخواست / تغییر ساختمان'),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
