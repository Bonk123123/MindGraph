import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/cognition/presentation/l10n/cognition_strings.dart';
import '../../features/journal/presentation/journal_sign_in.dart';
import '../../l10n/app_localizations.dart';
import '../../shared/presentation/design_system/app_spacing.dart';
import '../../shared/presentation/widgets/app_form.dart';
import '../../shared/presentation/widgets/app_status.dart';
import '../di/identity_providers.dart';
import '../theme/mind_graph_mark.dart';

class SessionPage extends ConsumerWidget {
  const SessionPage({
    required this.registering,
    required this.destination,
    super.key,
  });

  final bool registering;
  final String destination;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionControllerProvider);
    final strings = AppLocalizations.of(context);
    if (session.status == SessionStatus.restoring) {
      return Scaffold(body: AppLoading(label: strings.loading));
    }
    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          const RepaintBoundary(
            child: CustomPaint(painter: MindGraphBackdrop()),
          ),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: Center(
                    child: _panel(
                      context,
                      session.status == SessionStatus.authenticating,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _panel(BuildContext context, bool submitting) {
    final strings = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final journal = !registering && Uri.parse(destination).path == '/journal';
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.medium,
        vertical: AppSpacing.large,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 408),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Center(child: MindGraphMark(size: 54)),
            const SizedBox(height: AppSpacing.small),
            Text(
              strings.appTitle,
              textAlign: TextAlign.center,
              style: theme.textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.w600,
                letterSpacing: -1,
              ),
            ),
            const SizedBox(height: AppSpacing.large),
            DecoratedBox(
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: theme.colorScheme.outlineVariant),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (journal)
                    const JournalSignIn()
                  else
                    _Credentials(
                      registering: registering,
                      submitting: submitting,
                    ),
                  TextButton(
                    onPressed: submitting ? null : () => _switchMode(context),
                    child: Text(
                      registering ? strings.signIn : strings.register,
                      textAlign: TextAlign.center,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.medium),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _switchMode(BuildContext context) {
    context.go(
      Uri(
        path: registering ? '/sign-in' : '/register',
        queryParameters: {'from': destination},
      ).toString(),
    );
  }
}

class _Credentials extends ConsumerStatefulWidget {
  const _Credentials({required this.registering, required this.submitting});

  final bool registering;
  final bool submitting;

  @override
  ConsumerState<_Credentials> createState() => _CredentialsState();
}

class _CredentialsState extends ConsumerState<_Credentials> {
  final _form = GlobalKey<FormState>();
  String _username = '';
  String _email = '';
  String _password = '';
  IdentityFailure? _failure;
  bool _submitting = false;

  Future<void> _submit() async {
    if (_submitting || widget.submitting) return;
    setState(() {
      _submitting = true;
      _failure = null;
    });
    try {
      final session = ref.read(sessionControllerProvider.notifier);
      if (widget.registering) {
        await session.register(_username, _email, _password);
      } else {
        await session.signIn(_email, _password);
      }
    } on IdentityFailure catch (failure) {
      if (mounted) _failure = failure;
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final login = CognitionStrings.of(context);
    final submitting = widget.submitting || _submitting;
    final error = switch (_failure) {
      null => null,
      IdentityFailure.invalidUsername => strings.invalidUsername,
      IdentityFailure.invalidEmail when widget.registering =>
        login.invalidEmail,
      IdentityFailure.invalidEmail => strings.checkCredentials,
      IdentityFailure.invalidPassword when widget.registering =>
        strings.invalidRegistrationPassword,
      IdentityFailure.invalidPassword => strings.checkCredentials,
      IdentityFailure.invalidCredentials => login.invalidCredentials,
      IdentityFailure.duplicateEmail => strings.duplicateEmail,
      _ => widget.registering ? strings.registrationFailed : login.signInFailed,
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
      child: AppForm(
        formKey: _form,
        submitLabel: widget.registering ? strings.register : strings.signIn,
        submitting: submitting,
        onSubmit: _submit,
        fields: [
          if (widget.registering)
            TextFormField(
              enabled: !submitting,
              decoration: InputDecoration(
                labelText: strings.username,
                prefixIcon: const Icon(Icons.person_outline_rounded),
              ),
              textInputAction: TextInputAction.next,
              onChanged: (value) => _username = value,
            ),
          TextFormField(
            enabled: !submitting,
            decoration: InputDecoration(
              labelText: login.email,
              prefixIcon: const Icon(Icons.mail_outline_rounded),
            ),
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            autofillHints: const [AutofillHints.username],
            onChanged: (value) => _email = value,
          ),
          TextFormField(
            enabled: !submitting,
            decoration: InputDecoration(
              labelText: login.password,
              prefixIcon: const Icon(Icons.lock_outline_rounded),
            ),
            obscureText: true,
            autofillHints: [
              widget.registering
                  ? AutofillHints.newPassword
                  : AutofillHints.password,
            ],
            onChanged: (value) => _password = value,
            onFieldSubmitted: (_) => _submit(),
          ),
          if (error != null)
            Semantics(
              liveRegion: true,
              child: Text(
                error,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
    );
  }
}
