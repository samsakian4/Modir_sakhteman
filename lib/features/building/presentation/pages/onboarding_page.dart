import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/app_dimensions.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../authentication/presentation/providers/auth_provider.dart';
import '../../../authentication/presentation/providers/auth_state.dart';
import '../../data/building_repository.dart';

/// Shown to a signed-in user who has no building yet:
/// create a new building (become its manager) or join one with an invite code.
class OnboardingPage extends ConsumerStatefulWidget {
  const OnboardingPage({super.key});
  @override
  ConsumerState<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends ConsumerState<OnboardingPage> {
  final GlobalKey<FormState> _createKey = GlobalKey<FormState>();
  final GlobalKey<FormState> _joinKey = GlobalKey<FormState>();
  final TextEditingController _buildingName = TextEditingController();
  final TextEditingController _code = TextEditingController();
  final TextEditingController _unit = TextEditingController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final String? invite = ref.read(pendingInviteProvider);
    if (invite != null) _code.text = invite;
  }

  @override
  void dispose() {
    _buildingName.dispose();
    _code.dispose();
    _unit.dispose();
    super.dispose();
  }

  Future<void> _run(Future<dynamic> Function() action, {String? success}) async {
    setState(() => _busy = true);
    final dynamic result = await action();
    if (!mounted) return;
    setState(() => _busy = false);
    result.fold(
      (failure) => AppSnackbar.error(context, failure.message),
      (_) async {
        ref.read(pendingInviteProvider.notifier).set(null);
        await ref.read(authProvider.notifier).refreshProfile();
        if (mounted && success != null) AppSnackbar.success(context, success);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final AuthState auth = ref.watch(authProvider);
    final String name = auth is AuthAuthenticated ? auth.fullName : '';
    final BuildingRepository repo = ref.read(buildingRepositoryProvider);

    return DefaultTabController(
      length: 2,
      initialIndex: ref.read(pendingInviteProvider) != null ? 1 : 0,
      child: Scaffold(
        appBar: AppBar(
          title: Text(name.isEmpty ? 'شروع' : 'خوش آمدید، $name'),
          actions: [IconButton(icon: const Icon(Icons.logout_rounded), tooltip: 'خروج', onPressed: () => ref.read(authProvider.notifier).logout())],
          bottom: const TabBar(tabs: [Tab(text: 'ساخت ساختمان'), Tab(text: 'ورود با کد دعوت')]),
        ),
        body: TabBarView(
          children: [
            _pad(Form(
              key: _createKey,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('نام ساختمان خود را وارد کنید. شما مدیر ساختمان خواهید شد و می‌توانید با ساخت لینک دعوت، ساکنین را اضافه کنید.', style: Theme.of(context).textTheme.bodyMedium),
                const SizedBox(height: AppDimensions.spaceL),
                TextFormField(
                  controller: _buildingName,
                  enabled: !_busy,
                  decoration: const InputDecoration(labelText: 'نام ساختمان', prefixIcon: Icon(Icons.apartment_outlined)),
                  validator: (v) => (v == null || v.trim().isEmpty) ? 'نام ساختمان اجباری است.' : null,
                ),
                const SizedBox(height: AppDimensions.spaceL),
                FilledButton(
                  onPressed: _busy
                      ? null
                      : () {
                          if (_createKey.currentState?.validate() ?? false) _run(() => repo.createBuilding(_buildingName.text.trim()), success: 'ساختمان ساخته شد.');
                        },
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(AppDimensions.minTouchTarget)),
                  child: const Text('ساخت ساختمان و مدیر شدن'),
                ),
              ]),
            )),
            _pad(Form(
              key: _joinKey,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('کد دعوتی که مدیر ساختمان برای شما فرستاده را وارد کنید و واحد خود را معرفی کنید. پس از تأیید مدیر، به اطلاعات ساختمان از زمان ورود شما دسترسی خواهید داشت.', style: Theme.of(context).textTheme.bodyMedium),
                const SizedBox(height: AppDimensions.spaceL),
                TextFormField(
                  controller: _code,
                  enabled: !_busy,
                  textDirection: TextDirection.ltr,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(labelText: 'کد دعوت', prefixIcon: Icon(Icons.vpn_key_outlined)),
                  validator: (v) => (v == null || v.trim().isEmpty) ? 'کد دعوت اجباری است.' : null,
                ),
                const SizedBox(height: AppDimensions.spaceM),
                TextFormField(
                  controller: _unit,
                  enabled: !_busy,
                  decoration: const InputDecoration(labelText: 'شماره / نام واحد شما', hintText: 'مثلاً واحد ۴ یا طبقه ۲ غربی', prefixIcon: Icon(Icons.door_front_door_outlined)),
                  validator: (v) => (v == null || v.trim().isEmpty) ? 'واحد خود را مشخص کنید.' : null,
                ),
                const SizedBox(height: AppDimensions.spaceL),
                FilledButton(
                  onPressed: _busy
                      ? null
                      : () {
                          if (_joinKey.currentState?.validate() ?? false) {
                            _run(() => repo.joinBuilding(code: _code.text.trim(), unit: _unit.text.trim()), success: 'درخواست شما برای مدیر ارسال شد.');
                          }
                        },
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(AppDimensions.minTouchTarget)),
                  child: const Text('ارسال درخواست عضویت'),
                ),
              ]),
            )),
          ],
        ),
      ),
    );
  }

  Widget _pad(Widget child) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppDimensions.spaceL),
          child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 420), child: child),
        ),
      );
}
