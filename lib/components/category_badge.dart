import 'package:flutter/material.dart';

import '../theme/theme_constants.dart';

class CategoryBadge extends StatelessWidget {
  final String label;
  final Color? color;
  final IconData? icon;
  final bool showIcon;
  final bool iconOnly;
  final double? size;

  const CategoryBadge({
    super.key,
    required this.label,
    this.color,
    this.icon,
    this.showIcon = true,
    this.iconOnly = false,
    this.size,
  });

  @override
  Widget build(BuildContext context) {
    final style = CategoryStyle.getStyle(label);
    final badgeColor = color ?? style.color;
    final badgeIcon = icon ?? style.icon;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final raised = isDark ? AppColors.darkSurfaceElevated : AppColors.gray100;
    final secondary = isDark ? AppColors.darkTextSecondary : AppColors.gray600;

    // Avatar: neutral circle, icon in secondary text. Hue lives only in the
    // 8px dot of the tag form below.
    if (iconOnly) {
      final s = size ?? 36.0;
      return Container(
        width: s,
        height: s,
        decoration: BoxDecoration(color: raised, shape: BoxShape.circle),
        child: Icon(badgeIcon, size: s >= 36 ? 18 : 16, color: secondary),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: raised,
        borderRadius: const BorderRadius.all(Radius.circular(6)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showIcon) ...[
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: badgeColor,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
          ],
          Flexible(
            child: Text(
              label,
              style: AppTypography.labelMedium.copyWith(
                color: isDark ? AppColors.darkText : AppColors.gray900,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
