import 'package:flutter/material.dart';

import '../../../../core/utils/validators.dart';

class EmailTextField extends StatelessWidget {
  const EmailTextField({super.key, required this.controller, this.enabled = true, this.textInputAction = TextInputAction.next});
  final TextEditingController controller;
  final bool enabled;
  final TextInputAction textInputAction;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      enabled: enabled,
      keyboardType: TextInputType.emailAddress,
      autofillHints: const [AutofillHints.email],
      textDirection: TextDirection.ltr,
      textInputAction: textInputAction,
      decoration: const InputDecoration(labelText: 'ایمیل', hintText: 'name@gmail.com', prefixIcon: Icon(Icons.email_outlined)),
      validator: Validators.email,
    );
  }
}
