import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/presentation/design_system/app_spacing.dart';
import '../../shared/presentation/widgets/app_form.dart';
import '../../shared/presentation/widgets/app_status.dart';
import '../di/identity_providers.dart';

class ClusterSessionGate extends ConsumerWidget {
  const ClusterSessionGate({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionControllerProvider);
    if (session.status == SessionStatus.signedIn) return child;
    final russian = Localizations.localeOf(context).languageCode == 'ru';

    return Scaffold(
      appBar: AppBar(title: Text(russian ? 'Кластеры' : 'Clusters')),
      body: session.status == SessionStatus.restoring
          ? AppLoading(label: russian ? 'Загрузка…' : 'Loading…')
          : _SignIn(
              submitting: session.status == SessionStatus.authenticating,
              russian: russian,
            ),
    );
  }
}

class _SignIn extends ConsumerStatefulWidget {
  const _SignIn({
    required this.submitting,
    required this.russian,
  });

  final bool submitting;
  final bool russian;

  @override
  ConsumerState<_SignIn> createState() => _SignInState();
}

class _SignInState extends ConsumerState<_SignIn> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  IdentityFailure? _failure;
  bool _submitting = false;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting || widget.submitting) return;
    setState(() {
      _submitting = true;
      _failure = null;
    });
    try {
      await ref
          .read(sessionControllerProvider.notifier)
          .signIn(_email.text, _password.text);
    } on IdentityFailure catch (failure) {
      _failure = failure;
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final russian = widget.russian;
    final submitting = _submitting || widget.submitting;
    final failure = switch (_failure) {
      null => null,
      IdentityFailure.invalidEmail ||
      IdentityFailure.invalidPassword ||
      IdentityFailure.invalidCredentials =>
        russian ? 'Проверьте почту и пароль.' : 'Check your email and password.',
      _ => russian
          ? 'Не удалось войти. Повторите попытку.'
          : 'Sign-in failed. Try again.',
    };

    return SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.large),
            child: AppForm(
              formKey: _form,
              submitLabel: russian ? 'Войти' : 'Sign in',
              submitting: submitting,
              onSubmit: _submit,
              fields: [
                TextFormField(
                  controller: _email,
                  enabled: !submitting,
                  decoration: InputDecoration(
                    labelText: russian ? 'Электронная почта' : 'Email',
                  ),
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.next,
                  autofillHints: const [AutofillHints.username],
                ),
                TextFormField(
                  controller: _password,
                  enabled: !submitting,
                  decoration: InputDecoration(
                    labelText: russian ? 'Пароль' : 'Password',
                  ),
                  obscureText: true,
                  onFieldSubmitted: (_) => _submit(),
                  autofillHints: const [AutofillHints.password],
                ),
                if (failure != null)
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      failure,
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
