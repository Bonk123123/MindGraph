import 'package:flutter/material.dart';

import '../design_system/app_spacing.dart';
import 'app_content.dart';

class AppLoading extends StatelessWidget {
  const AppLoading({required this.label, super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    return _StatusContent(
      leading: MediaQuery.disableAnimationsOf(context)
          ? const Icon(Icons.hourglass_empty)
          : const ExcludeSemantics(child: CircularProgressIndicator()),
      title: label,
      announce: true,
    );
  }
}

class AppEmpty extends StatelessWidget {
  const AppEmpty({
    required this.title,
    this.message,
    this.action,
    this.icon,
    super.key,
  });

  final String title;
  final String? message;
  final Widget? action;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => _StatusContent(
    title: title,
    message: message,
    action: action,
    leading: icon == null ? null : AppIconTile(icon!),
  );
}

class AppError extends StatelessWidget {
  const AppError({
    required this.title,
    this.message,
    this.retryLabel,
    this.onRetry,
    super.key,
  }) : assert((retryLabel == null) == (onRetry == null));

  final String title;
  final String? message;
  final String? retryLabel;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => _StatusContent(
    leading: AppIconTile(
      Icons.error_outline,
      color: Theme.of(context).colorScheme.error,
    ),
    title: title,
    message: message,
    announce: true,
    action: onRetry == null
        ? null
        : OutlinedButton(onPressed: onRetry, child: Text(retryLabel!)),
  );
}

class _StatusContent extends StatelessWidget {
  const _StatusContent({
    required this.title,
    this.message,
    this.leading,
    this.action,
    this.announce = false,
  });

  final String title;
  final String? message;
  final Widget? leading;
  final Widget? action;
  final bool announce;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.large),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            container: true,
            liveRegion: announce,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (leading != null) ...[
                  leading!,
                  const SizedBox(height: AppSpacing.medium),
                ],
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                if (message != null) ...[
                  const SizedBox(height: AppSpacing.small),
                  Text(message!, textAlign: TextAlign.center),
                ],
              ],
            ),
          ),
          if (action != null) ...[
            const SizedBox(height: AppSpacing.medium),
            action!,
          ],
        ],
      ),
    ),
  );
}
