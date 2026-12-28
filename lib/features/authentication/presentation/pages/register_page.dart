import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/constants/app_dimensions.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/utils/validators.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../building/data/building_repository.dart';
import '../providers/auth_provider.dart';
import '../providers/auth_state.dart';
import '../widgets/password_text_field.dart';
import '../widgets/email_text_field.dart';
import '../widgets/phone_text_field.dart';

class RegisterPage extends ConsumerStatefulWidget {
  const RegisterPage({super.key});
  @override
  ConsumerState<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends ConsumerState<RegisterPage> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _name = TextEditingController();
  final TextEditingController _phone = TextEditingController();
  final TextEditingController _email = TextEditingController();
  String? _sentTo;
  final TextEditingController _password = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final SignUpResult r = await ref.read(authProvider.notifier).signUp(
          fullName: _name.text.trim(),
          phone: CurrencyFormatter.toEnglishDigits(_phone.text.trim()),
          email: _email.text.trim(),
          password: _password.text,
        );
    if (r == SignUpResult.confirmEmail && mounted) setState(() => _sentTo = _email.text.trim());
  }

  Future<void> _resend() async {
    final String? err = await ref.read(authProvider.notifier).resendConfirmation(_sentTo!);
    if (!mounted) return;
    err == null ? AppSnackbar.success(context, 'ایمیل تأیید دوباره ارسال شد.') : AppSnackbar.error(context, err);
  }

  Widget _confirmView() {
    return Scaffold(
      appBar: AppBar(title: const Text('تأیید ایمیل')),
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(AppDimensions.spaceL),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Icon(Icons.mark_email_read_outlined, size: 72),
                  const SizedBox(height: AppDimensions.spaceM),
                  Text('ایمیل تأیید ارسال شد', textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: AppDimensions.spaceS),
                  Text('لینک تأیید به $_sentTo ارسال شد. آن را باز کنید، سپس وارد شوید. (پوشهٔ اسپم را هم ببینید.)', textAlign: TextAlign.center),
                  const SizedBox(height: AppDimensions.spaceL),
                  FilledButton(onPressed: () => context.go(AppRoutes.login), child: const Text('رفتن به ورود')),
                  TextButton(onPressed: _resend, child: const Text('ارسال دوبارهٔ ایمیل تأیید')),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AuthState>(authProvider, (previous, next) {
      if (next case AuthUnauthenticated(:final errorMessage?)) {
        if (previous is AuthLoading) AppSnackbar.error(context, errorMessage);
      }
    });
    final bool busy = ref.watch(authProvider) is AuthLoading;
    final String? invite = ref.watch(pendingInviteProvider);

    if (_sentTo != null) return _confirmView();
    return Scaffold(
      appBar: AppBar(title: const Text('ثبت‌نام')),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppDimensions.spaceL),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (invite != null) ...[
                      Card(child: Padding(padding: const EdgeInsets.all(12), child: Text('با کد دعوت $invite وارد ساختمان می‌شوید. ابتدا ثبت‌نام کنید.'))),
                      const SizedBox(height: AppDimensions.spaceM),
                    ],
                    TextFormField(
                      controller: _name,
                      enabled: !busy,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(labelText: 'نام و نام خانوادگی', prefixIcon: Icon(Icons.person_outline)),
                      validator: (v) => Validators.required(v, fieldName: 'نام'),
                    ),
                    const SizedBox(height: AppDimensions.spaceM),
                    EmailTextField(controller: _email, enabled: !busy),
                    Padding(padding: const EdgeInsets.only(top: 4, right: 12), child: Text('ایمیل برای ورود و بازیابی رمز عبور استفاده می‌شود.', style: Theme.of(context).textTheme.bodySmall)),
                    const SizedBox(height: AppDimensions.spaceM),
                    PhoneTextField(controller: _phone, enabled: !busy),
                    const SizedBox(height: AppDimensions.spaceM),
                    PasswordTextField(controller: _password, enabled: !busy, onSubmitted: (_) => _submit()),
                    const SizedBox(height: AppDimensions.spaceL),
                    FilledButton(
                      onPressed: busy ? null : _submit,
                      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(AppDimensions.minTouchTarget)),
                      child: busy ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white)) : const Text('ثبت‌نام'),
                    ),
                    TextButton(onPressed: busy ? null : () => context.go(AppRoutes.login), child: const Text('قبلاً ثبت‌نام کرده‌اید؟ ورود')),
                    const SizedBox(height: AppDimensions.spaceL),
                    Center(child: Text(AppConstants.appName, style: Theme.of(context).textTheme.bodySmall)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
