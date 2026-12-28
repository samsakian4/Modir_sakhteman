import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router.dart';
import '../../../../core/constants/app_dimensions.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../providers/auth_provider.dart';
import '../widgets/email_text_field.dart';

class ForgotPasswordPage extends ConsumerStatefulWidget {
  const ForgotPasswordPage({super.key});
  @override
  ConsumerState<ForgotPasswordPage> createState() => _ForgotPasswordPageState();
}

class _ForgotPasswordPageState extends ConsumerState<ForgotPasswordPage> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _email = TextEditingController();
  final TextEditingController _code = TextEditingController();
  bool _busy = false;
  bool _sent = false;

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _busy = true);
    final String? err = await ref.read(authProvider.notifier).sendPasswordReset(_email.text.trim());
    if (!mounted) return;
    setState(() => _busy = false);
    if (err != null) {
      AppSnackbar.error(context, err);
    } else {
      setState(() => _sent = true);
    }
  }

  Future<void> _verifyCode() async {
    final String code = _code.text.trim();
    if (code.length < 6) {
      AppSnackbar.error(context, 'کد را کامل وارد کنید.');
      return;
    }
    setState(() => _busy = true);
    final String? err = await ref.read(authProvider.notifier).verifyRecoveryCode(email: _email.text.trim(), code: code);
    if (!mounted) return;
    setState(() => _busy = false);
    if (err != null) {
      AppSnackbar.error(context, err);
    } else {
      ref.read(recoveryProvider.notifier).set(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('فراموشی رمز عبور')),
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
                    const Text('ایمیل حساب خود را وارد کنید تا لینک تغییر رمز برایتان ارسال شود.'),
                    const SizedBox(height: AppDimensions.spaceM),
                    EmailTextField(controller: _email, enabled: !_busy && !_sent, textInputAction: TextInputAction.done),
                    const SizedBox(height: AppDimensions.spaceM),
                    FilledButton(
                      onPressed: _busy ? null : _send,
                      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(AppDimensions.minTouchTarget)),
                      child: _busy && !_sent ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white)) : Text(_sent ? 'ارسال دوباره' : 'ارسال لینک بازیابی'),
                    ),
                    if (_sent) ...[
                      const SizedBox(height: AppDimensions.spaceL),
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const Text('ایمیل ارسال شد ✅ لینک داخل آن را باز کنید؛ پیام «با موفقیت انجام شد» نشان داده می‌شود و مستقیم وارد صفحهٔ تعیین رمز جدید می‌شوید.'),
                              const SizedBox(height: 8),
                              const Text('اگر لینک را در مرورگر دیگری باز می‌کنید، کدی که در ایمیل آمده را اینجا وارد کنید:'),
                              const SizedBox(height: 8),
                              TextField(
                                controller: _code,
                                keyboardType: TextInputType.number,
                                textDirection: TextDirection.ltr,
                                textAlign: TextAlign.center,
                                maxLength: 8,
                                decoration: const InputDecoration(labelText: 'کد ایمیل', counterText: ''),
                              ),
                              const SizedBox(height: 8),
                              OutlinedButton(onPressed: _busy ? null : _verifyCode, child: const Text('تأیید کد')),
                            ],
                          ),
                        ),
                      ),
                    ],
                    TextButton(onPressed: () => context.go(AppRoutes.login), child: const Text('بازگشت به ورود')),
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
