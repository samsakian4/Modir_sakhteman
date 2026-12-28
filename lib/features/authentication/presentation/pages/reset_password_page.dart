import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/app_dimensions.dart';
import '../../../../core/services/supabase_service.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../providers/auth_provider.dart';
import '../widgets/password_text_field.dart';

class ResetPasswordPage extends ConsumerStatefulWidget {
  const ResetPasswordPage({super.key});
  @override
  ConsumerState<ResetPasswordPage> createState() => _ResetPasswordPageState();
}

class _ResetPasswordPageState extends ConsumerState<ResetPasswordPage> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _pass = TextEditingController();
  final TextEditingController _confirm = TextEditingController();
  bool _checking = true;
  bool _hasSession = false;
  bool _busy = false;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _waitForSession();
  }

  /// The recovery link is exchanged for a session asynchronously; wait up to ~8s.
  void _waitForSession() {
    int tries = 0;
    _poll = Timer.periodic(const Duration(milliseconds: 400), (t) {
      tries++;
      final bool ok = SupabaseService.auth.currentSession != null;
      if (ok || tries >= 20) {
        t.cancel();
        if (mounted) setState(() {
          _hasSession = ok;
          _checking = false;
        });
      }
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    _pass.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _busy = true);
    final AuthNotifier auth = ref.read(authProvider.notifier);
    final String? err = await auth.updatePassword(_pass.text);
    if (!mounted) return;
    setState(() => _busy = false);
    if (err != null) {
      AppSnackbar.error(context, err);
      return;
    }
    AppSnackbar.success(context, 'رمز عبور با موفقیت تغییر کرد.');
    await auth.refreshProfile();
    ref.read(recoveryProvider.notifier).set(false);
  }

  void _restart() {
    ref.read(recoveryProvider.notifier).set(false);
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    Widget body;
    if (_checking) {
      body = const Center(child: CircularProgressIndicator());
    } else if (!_hasSession) {
      body = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Icon(Icons.link_off_rounded, size: 64, color: scheme.error),
          const SizedBox(height: AppDimensions.spaceM),
          const Text('لینک نامعتبر یا منقضی شده است. دوباره درخواست بازیابی بدهید.', textAlign: TextAlign.center),
          const SizedBox(height: AppDimensions.spaceL),
          FilledButton(onPressed: _restart, child: const Text('شروع دوباره')),
        ],
      );
    } else {
      body = Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Icon(Icons.check_circle_rounded, size: 64, color: Colors.green.shade700),
            const SizedBox(height: AppDimensions.spaceS),
            Text('لینک با موفقیت تأیید شد', textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: AppDimensions.spaceS),
            const Text('رمز عبور جدید خود را وارد کنید.', textAlign: TextAlign.center),
            const SizedBox(height: AppDimensions.spaceL),
            PasswordTextField(controller: _pass, label: 'رمز عبور جدید', enabled: !_busy, textInputAction: TextInputAction.next),
            const SizedBox(height: AppDimensions.spaceM),
            PasswordTextField(
              controller: _confirm,
              label: 'تکرار رمز عبور جدید',
              enabled: !_busy,
              onSubmitted: (_) => _submit(),
              validator: (v) => v == _pass.text ? null : 'رمزها یکسان نیستند.',
            ),
            const SizedBox(height: AppDimensions.spaceL),
            FilledButton(
              onPressed: _busy ? null : _submit,
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(AppDimensions.minTouchTarget)),
              child: _busy ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white)) : const Text('ذخیرهٔ رمز جدید'),
            ),
          ],
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('تغییر رمز عبور'), automaticallyImplyLeading: false),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppDimensions.spaceL),
            child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 400), child: body),
          ),
        ),
      ),
    );
  }
}
