import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/di/identity_providers.dart';
import '../../../shared/presentation/design_system/app_spacing.dart';
import '../../../shared/presentation/widgets/app_status.dart';
import 'l10n/journal_strings.dart';

class JournalSignIn extends ConsumerStatefulWidget {
  const JournalSignIn({super.key});

  @override
  ConsumerState<JournalSignIn> createState() => _JournalSignInState();
}

class _JournalSignInState extends ConsumerState<JournalSignIn> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _submitting = false;
  IdentityFailure? _failure;

  Future<void> _signIn() async {
    if (_submitting) return;
    setState(() {
      _submitting = true;
      _failure = null;
    });
    try {
      await ref
          .read(sessionControllerProvider.notifier)
          .signIn(_email.text, _password.text);
    } on IdentityFailure catch (failure) {
      if (mounted) setState(() => _failure = failure);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = JournalStrings.of(context);
    final status = ref.watch(
      sessionControllerProvider.select((state) => state.status),
    );
    if (status == SessionStatus.restoring) {
      return AppLoading(label: strings.loading);
    }

    final failure = _failure;
    final submitting = _submitting || status == SessionStatus.authenticating;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(AppSpacing.large),
          children: [
            Text(
              strings.signedOut,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: AppSpacing.medium),
            TextField(
              controller: _email,
              readOnly: submitting,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                labelText: strings.email,
                prefixIcon: const Icon(Icons.mail_outline_rounded),
              ),
            ),
            const SizedBox(height: AppSpacing.medium),
            TextField(
              controller: _password,
              readOnly: submitting,
              obscureText: true,
              onSubmitted: submitting ? null : (_) => _signIn(),
              decoration: InputDecoration(
                labelText: strings.password,
                prefixIcon: const Icon(Icons.lock_outline_rounded),
              ),
            ),
            if (failure != null)
              Semantics(
                liveRegion: true,
                child: Text(
                  strings.signInError(failure),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            const SizedBox(height: AppSpacing.medium),
            FilledButton(
              onPressed: submitting ? null : _signIn,
              child: Text(submitting ? strings.signingIn : strings.signIn),
            ),
          ],
        ),
      ),
    );
  }
}
