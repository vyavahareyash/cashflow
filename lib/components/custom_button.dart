import 'package:flutter/material.dart';

import '../theme/theme_constants.dart';

enum ButtonVariant { primary, secondary, outlined, text, danger }

class CustomButton extends StatelessWidget {
  final String label;
  final VoidCallback onPressed;
  final ButtonVariant variant;
  final IconData? icon;
  final bool isLoading;
  final bool isEnabled;
  final double? width;
  final double? height;

  const CustomButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.variant = ButtonVariant.primary,
    this.icon,
    this.isLoading = false,
    this.isEnabled = true,
    this.width,
    this.height,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    Color backgroundColor;
    Color textColor;
    Color borderColor;

    final text = isDark ? AppColors.darkText : AppColors.gray900;

    switch (variant) {
      case ButtonVariant.primary:
        backgroundColor = isDark ? AppColors.emerald400 : AppColors.emerald700;
        textColor = isDark ? AppColors.emerald900 : AppColors.white;
        borderColor = Colors.transparent;
        break;
      case ButtonVariant.secondary:
        backgroundColor = isDark
            ? AppColors.darkSurfaceElevated
            : AppColors.gray100;
        textColor = text;
        borderColor = Colors.transparent;
        break;
      case ButtonVariant.outlined:
        backgroundColor = Colors.transparent;
        textColor = text;
        borderColor = isDark ? AppColors.gray700 : AppColors.gray300;
        break;
      case ButtonVariant.danger:
        backgroundColor = AppColors.danger;
        textColor = AppColors.white;
        borderColor = Colors.transparent;
        break;
      case ButtonVariant.text:
        backgroundColor = Colors.transparent;
        textColor = isDark ? AppColors.darkTextSecondary : AppColors.gray600;
        borderColor = Colors.transparent;
        break;
    }

    final Widget content = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (isLoading)
          SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              valueColor: AlwaysStoppedAnimation<Color>(textColor),
            ),
          )
        else if (icon != null) ...[
          Icon(icon, size: 18, color: textColor),
          const SizedBox(width: AppSpacing.sm),
        ],
        Text(label, style: AppTypography.labelLarge.copyWith(color: textColor)),
      ],
    );

    return SizedBox(
      width: width ?? double.infinity,
      height: height ?? 44,
      child: ElevatedButton(
        onPressed: isEnabled && !isLoading ? onPressed : null,
        style: ElevatedButton.styleFrom(
          backgroundColor: backgroundColor,
          foregroundColor: textColor,
          surfaceTintColor: Colors.transparent,
          shadowColor: Colors.transparent,
          disabledBackgroundColor: isDark
              ? AppColors.darkSurfaceElevated
              : AppColors.gray100,
          disabledForegroundColor: isDark
              ? AppColors.darkTextSecondary
              : AppColors.gray400,
          shape: RoundedRectangleBorder(
            borderRadius: AppBorderRadius.smallBorder,
            side: BorderSide(color: borderColor),
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg,
            vertical: AppSpacing.sm,
          ),
          elevation: 0,
        ),
        child: content,
      ),
    );
  }
}
