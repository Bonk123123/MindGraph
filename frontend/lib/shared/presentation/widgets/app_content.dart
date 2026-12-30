import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Keep reading and editing surfaces centered within their own viewport.
EdgeInsets contentPadding(
  double width, {
  double maxWidth = 760,
  double bottom = 32,
}) {
  final gutter = width < 600 ? 16.0 : 24.0;
  final horizontal = math.max(gutter, (width - maxWidth) / 2);
  return EdgeInsets.fromLTRB(horizontal, 16, horizontal, bottom);
}

class AppIconTile extends StatelessWidget {
  const AppIconTile(this.icon, {this.color, super.key});

  final IconData icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final accent = color ?? Theme.of(context).colorScheme.primary;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: SizedBox.square(
        dimension: 40,
        child: Icon(icon, color: accent, size: 22),
      ),
    );
  }
}

class PreviewCard extends StatelessWidget {
  const PreviewCard({
    required this.title,
    required this.content,
    required this.icon,
    required this.onTap,
    this.metadata,
    this.trailing,
    super.key,
  });

  final String title;
  final String content;
  final Widget icon;
  final Widget? metadata;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        contentPadding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
        horizontalTitleGap: 14,
        titleAlignment: ListTileTitleAlignment.top,
        hoverColor: colors.primary.withValues(alpha: 0.07),
        focusColor: colors.primary.withValues(alpha: 0.12),
        leading: icon,
        title: Text(
          title,
          style: theme.textTheme.titleMedium,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            Text(
              content,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            if (metadata != null) metadata!,
          ],
        ),
        trailing:
            trailing ??
            Icon(Icons.chevron_right_rounded, color: colors.onSurfaceVariant),
        onTap: onTap,
      ),
    );
  }
}
