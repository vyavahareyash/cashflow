import 'package:flutter/material.dart';

import '../theme/theme_constants.dart';
import 'custom_button.dart';

class AppDialogs {
  /// Shows a modal warning dialog for validation errors or constraints,
  /// rendering prominently above bottom sheets and soft keyboards.
  static Future<void> showWarning(
    BuildContext context, {
    String title = 'Validation error',
    required String message,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return showDialog<void>(
      context: context,
      builder: (dialogCtx) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: AppBreakpoints.maxDialogWidth,
          ),
          child: AlertDialog(
            backgroundColor: isDark ? AppColors.darkSurface : AppColors.white,
            shape: const RoundedRectangleBorder(
              borderRadius: AppBorderRadius.xlargeBorder,
            ),
            titlePadding: const EdgeInsets.fromLTRB(
              AppSpacing.xxl,
              AppSpacing.xxl,
              AppSpacing.xxl,
              AppSpacing.sm,
            ),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.xxl,
            ),
            actionsPadding: const EdgeInsets.fromLTRB(
              AppSpacing.xxl,
              AppSpacing.xxl,
              AppSpacing.xxl,
              AppSpacing.xxl,
            ),
            title: Row(
              children: [
                const Icon(
                  Icons.warning_amber_rounded,
                  color: AppColors.warning,
                  size: 20,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    title,
                    style: AppTypography.titleMedium.copyWith(
                      color: isDark ? AppColors.darkText : AppColors.gray900,
                    ),
                  ),
                ),
              ],
            ),
            content: Text(
              message,
              style: AppTypography.bodyMedium.copyWith(
                color: isDark ? AppColors.darkTextSecondary : AppColors.gray600,
              ),
            ),
            actionsAlignment: MainAxisAlignment.end,
            actions: [
              CustomButton(
                label: 'OK',
                width: 96,
                onPressed: () => Navigator.pop(dialogCtx),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
