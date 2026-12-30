import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/di/identity_providers.dart';
import '../../../app/di/profile_providers.dart';
import '../../../shared/presentation/design_system/app_spacing.dart';
import '../../../shared/presentation/widgets/app_content.dart';
import '../../../shared/presentation/widgets/app_status.dart';
import '../../../shared/presentation/widgets/confirm_destructive_action.dart';
import '../application/profile_failure.dart';
import 'l10n/profile_strings.dart';
import 'profile_controller.dart';

class ProfilePage extends StatelessWidget {
  const ProfilePage({super.key});

  @override
  Widget build(BuildContext context) => Localizations.override(
    context: context,
    delegates: const [ProfileStrings.delegate],
    child: const _ProfileScreen(),
  );
}

class _ProfileScreen extends ConsumerWidget {
  const _ProfileScreen();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = ProfileStrings.of(context);
    final session = ref.watch(sessionControllerProvider);
    final Widget body;
    if (session.status == SessionStatus.restoring) {
      body = AppLoading(label: strings.loading);
    } else if (session.sessionId == null) {
      body = AppEmpty(
        title: strings.signedOut,
        message: session.failure == IdentityFailure.storageUnavailable
            ? strings.failure(ProfileFailure.sessionCleanup)
            : null,
      );
    } else {
      body = _AccountBody(key: ObjectKey(session.sessionId));
    }
    return Scaffold(
      appBar: AppBar(title: Text(strings.title)),
      body: body,
    );
  }
}

class _AccountBody extends ConsumerWidget {
  const _AccountBody({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = ProfileStrings.of(context);
    final state = ref.watch(profileControllerProvider);
    final controller = ref.watch(profileControllerProvider.notifier);
    return state.account.when(
      loading: () => AppLoading(label: strings.loading),
      error: (_, _) => AppError(
        title: strings.failure(ProfileFailure.unavailable),
        retryLabel: strings.retry,
        onRetry: controller.retry,
      ),
      data: (account) {
        if (account == null) {
          return AppEmpty(
            title: strings.signedOut,
            message: state.failure == null
                ? null
                : strings.failure(state.failure!),
          );
        }
        final profile = account.profile;
        final settings = account.settings;
        final theme = Theme.of(context);
        final colors = theme.colorScheme;
        final details = _Section(
          title: strings.personalDetails,
          leading: CircleAvatar(
            backgroundColor: colors.primaryContainer,
            foregroundColor: colors.onPrimaryContainer,
            child: Text(
              profile.username
                  .trim()
                  .characters
                  .take(1)
                  .toString()
                  .toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.clip,
            ),
          ),
          child: _Editor(
            key: ObjectKey(profile),
            firstLabel: strings.username,
            firstIcon: Icons.person_outline_rounded,
            secondLabel: strings.email,
            secondIcon: Icons.mail_outline_rounded,
            firstValue: profile.username,
            secondValue: profile.email,
            secondKeyboard: TextInputType.emailAddress,
            submitLabel: strings.saveProfile,
            onSubmit: controller.updateProfile,
            submitting: state.submitting,
            feedback: _feedback(context, state, AccountAction.profile),
          ),
        );
        final preferences = _Section(
          title: strings.settings,
          leading: AppIconTile(Icons.tune_rounded, color: colors.secondary),
          child: _Editor(
            key: ObjectKey(settings),
            firstLabel: strings.language,
            firstIcon: Icons.language_rounded,
            secondLabel: strings.timezone,
            secondIcon: Icons.schedule_rounded,
            firstValue: settings.language,
            secondValue: settings.timezone,
            submitLabel: strings.saveSettings,
            onSubmit: controller.updateSettings,
            submitting: state.submitting,
            feedback: _feedback(context, state, AccountAction.settings),
          ),
        );
        return SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final wide =
                  constraints.maxWidth >= 900 &&
                  MediaQuery.textScalerOf(context).scale(16) <= 20;
              return SingleChildScrollView(
                padding: contentPadding(
                  constraints.maxWidth,
                  maxWidth: wide ? 960 : 600,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 16,
                  children: [
                    if (wide)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 16,
                        children: [
                          Expanded(child: details),
                          Expanded(child: preferences),
                        ],
                      )
                    else ...[
                      details,
                      preferences,
                    ],
                    _Section(
                      title: strings.security,
                      leading: AppIconTile(
                        Icons.shield_outlined,
                        color: colors.tertiary,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 16,
                        children: [
                          Text(
                            strings.signOutNotice,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                          _Editor(
                            firstLabel: strings.currentPassword,
                            firstIcon: Icons.lock_outline_rounded,
                            secondLabel: strings.newPassword,
                            secondIcon: Icons.key_rounded,
                            obscure: true,
                            wide: wide,
                            submitLabel: strings.changePassword,
                            onSubmit: controller.changePassword,
                            submitting: state.submitting,
                            feedback: _feedback(
                              context,
                              state,
                              AccountAction.password,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (state.action == AccountAction.delete)
                      _feedback(context, state, AccountAction.delete)!,
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: OutlinedButton.icon(
                        icon: const Icon(
                          Icons.delete_outline_rounded,
                          size: 20,
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: colors.error,
                          side: BorderSide(
                            color: colors.error.withValues(alpha: 0.45),
                          ),
                        ),
                        onPressed: state.submitting
                            ? null
                            : () async {
                                final confirmed =
                                    await confirmDestructiveAction(
                                      context,
                                      title: strings.delete,
                                      message: strings.deleteMessage,
                                      cancelLabel: strings.cancel,
                                      confirmLabel: strings.delete,
                                    );
                                if (confirmed && context.mounted) {
                                  await controller.deleteAccount();
                                }
                              },
                        label: Text(strings.delete),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }

  Widget? _feedback(
    BuildContext context,
    ProfileState state,
    AccountAction action,
  ) {
    if (state.action != action) return null;
    final strings = ProfileStrings.of(context);
    final message = switch ((state.failure, state.invalid)) {
      (final failure?, _) => strings.failure(failure),
      (_, final invalid?) => strings.invalid(invalid),
      _ => state.submitting ? strings.loading : strings.saved,
    };
    final error = state.failure != null || state.invalid != null;
    return Semantics(
      liveRegion: true,
      child: Text(
        message,
        style: TextStyle(
          color: error ? Theme.of(context).colorScheme.error : null,
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({
    required this.title,
    required this.leading,
    required this.child,
  });

  final String title;
  final Widget leading;
  final Widget child;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 20,
        children: [
          Row(
            spacing: 12,
            children: [
              leading,
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ],
          ),
          child,
        ],
      ),
    ),
  );
}

class _Editor extends StatefulWidget {
  const _Editor({
    required this.firstIcon,
    required this.secondIcon,
    required this.firstLabel,
    required this.secondLabel,
    required this.submitLabel,
    required this.onSubmit,
    required this.submitting,
    required this.feedback,
    this.firstValue = '',
    this.secondValue = '',
    this.secondKeyboard,
    this.obscure = false,
    this.wide = false,
    super.key,
  });

  final IconData firstIcon;
  final IconData secondIcon;
  final bool wide;
  final String firstLabel;
  final String secondLabel;
  final String firstValue;
  final String secondValue;
  final TextInputType? secondKeyboard;
  final bool obscure;
  final String submitLabel;
  final Future<void> Function(String, String) onSubmit;
  final bool submitting;
  final Widget? feedback;

  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  late final _first = TextEditingController(text: widget.firstValue);
  late final _second = TextEditingController(text: widget.secondValue);

  @override
  void dispose() {
    _first.dispose();
    _second.dispose();
    super.dispose();
  }

  void _submit() {
    if (widget.submitting) return;
    FocusScope.of(context).unfocus();
    widget.onSubmit(_first.text, _second.text);
  }

  @override
  Widget build(BuildContext context) {
    final first = TextFormField(
      controller: _first,
      enabled: !widget.submitting,
      obscureText: widget.obscure,
      autocorrect: !widget.obscure,
      enableSuggestions: !widget.obscure,
      textInputAction: TextInputAction.next,
      decoration: InputDecoration(
        labelText: widget.firstLabel,
        prefixIcon: Icon(widget.firstIcon),
      ),
    );
    final second = TextFormField(
      controller: _second,
      enabled: !widget.submitting,
      obscureText: widget.obscure,
      autocorrect: !widget.obscure,
      enableSuggestions: !widget.obscure,
      keyboardType: widget.secondKeyboard,
      decoration: InputDecoration(
        labelText: widget.secondLabel,
        prefixIcon: Icon(widget.secondIcon),
      ),
      onFieldSubmitted: (_) => _submit(),
    );
    return Form(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpacing.medium,
        children: [
          if (widget.wide)
            Row(
              spacing: 16,
              children: [
                Expanded(child: first),
                Expanded(child: second),
              ],
            )
          else ...[
            first,
            second,
          ],
          if (widget.feedback != null) widget.feedback!,
          FilledButton(
            onPressed: widget.submitting ? null : _submit,
            child: Text(widget.submitLabel),
          ),
        ],
      ),
    );
  }
}
