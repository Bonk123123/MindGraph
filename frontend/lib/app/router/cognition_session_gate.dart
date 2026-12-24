import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/cognition/presentation/l10n/cognition_strings.dart';
import '../../shared/presentation/widgets/app_form.dart';
import '../../shared/presentation/widgets/app_status.dart';
import '../di/identity_providers.dart';

class CognitionSessionGate extends ConsumerWidget {
  const CognitionSessionGate({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = CognitionStrings.of(context);
    final session = ref.watch(sessionControllerProvider);
    return switch (session.status) {
      SessionStatus.signedIn => child,
      SessionStatus.restoring => Scaffold(
        appBar: AppBar(),
        body: AppLoading(label: strings.restoringSession),
      ),
      SessionStatus.signedOut || SessionStatus.authenticating =>
        _CognitionSignIn(
          submitting: session.status == SessionStatus.authenticating,
        ),
    };
  }
}

class _CognitionSignIn extends ConsumerStatefulWidget {
  const _CognitionSignIn({required this.submitting});

  final bool submitting;

  @override
  ConsumerState<_CognitionSignIn> createState() => _CognitionSignInState();
}

class _CognitionSignInState extends ConsumerState<_CognitionSignIn> {
  final _form = GlobalKey<FormState>();
  var _email = '';
  var _password = '';
  IdentityFailure? _error;

  Future<void> _signIn() async {
    setState(() => _error = null);
    try {
      await ref.read(sessionControllerProvider.notifier).signIn(
        _email,
        _password,
      );
    } on IdentityFailure catch (failure) {
      if (!mounted) return;
      setState(() => _error = failure);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = CognitionStrings.of(context);
    final message = switch (_error) {
      null => null,
      IdentityFailure.invalidEmail => strings.invalidEmail,
      IdentityFailure.invalidPassword => strings.invalidPassword,
      IdentityFailure.invalidCredentials => strings.invalidCredentials,
      _ => strings.signInFailed,
    };
    return Scaffold(
      appBar: AppBar(title: Text(strings.signIn)),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: AppForm(
              formKey: _form,
              submitting: widget.submitting,
              submitLabel: strings.signIn,
              onSubmit: _signIn,
              fields: [
                TextFormField(
                  enabled: !widget.submitting,
                  decoration: InputDecoration(labelText: strings.email),
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.next,
                  onChanged: (value) => _email = value,
                ),
                TextFormField(
                  enabled: !widget.submitting,
                  decoration: InputDecoration(labelText: strings.password),
                  obscureText: true,
                  onChanged: (value) => _password = value,
                  onFieldSubmitted: (_) {
                    if (!widget.submitting) _signIn();
                  },
                ),
                if (message != null)
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      message,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
