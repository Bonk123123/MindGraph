import 'package:flutter/material.dart';

import '../design_system/app_spacing.dart';

class AppForm extends StatelessWidget {
  const AppForm({
    required this.formKey,
    required this.fields,
    required this.submitLabel,
    required this.onSubmit,
    this.submitting = false,
    super.key,
  });

  final GlobalKey<FormState> formKey;
  final List<Widget> fields;
  final String submitLabel;
  final VoidCallback onSubmit;
  final bool submitting;

  @override
  Widget build(BuildContext context) => Form(
    key: formKey,
    child: FocusTraversalGroup(
      child: SingleChildScrollView(
        primary: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpacing.medium,
          children: [
            ...fields,
            FilledButton(
              onPressed: submitting
                  ? null
                  : () {
                      if (formKey.currentState!.validate()) onSubmit();
                    },
              child: Text(submitLabel),
            ),
          ],
        ),
      ),
    ),
  );
}
