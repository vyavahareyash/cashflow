import 'package:flutter/material.dart';

import '../theme/theme_constants.dart';

class CustomInputField extends StatelessWidget {
  final TextEditingController? controller;
  final String label;
  final String? hint;
  final String? prefixText;
  final TextInputType keyboardType;
  final int maxLines;
  final int minLines;
  final IconData? prefixIcon;
  final Widget? suffixIcon;
  final String? Function(String?)? validator;
  final void Function(String)? onChanged;
  final bool obscureText;
  final bool autofocus;

  const CustomInputField({
    super.key,
    this.controller,
    required this.label,
    this.hint,
    this.prefixText,
    this.keyboardType = TextInputType.text,
    this.maxLines = 1,
    this.minLines = 1,
    this.prefixIcon,
    this.suffixIcon,
    this.validator,
    this.onChanged,
    this.obscureText = false,
    this.autofocus = false,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final borderColor = isDark ? AppColors.darkBorder : AppColors.gray200;
    final fillColor = isDark
        ? AppColors.darkSurfaceElevated
        : AppColors.gray100;
    final textColor = isDark ? AppColors.darkText : AppColors.gray900;
    final secondary = isDark ? AppColors.darkTextSecondary : AppColors.gray600;
    final hintColor = isDark ? AppColors.gray500 : AppColors.gray400;
    final focus = isDark ? AppColors.emerald400 : AppColors.emerald700;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: AppTypography.labelMedium.copyWith(color: secondary),
        ),
        const SizedBox(height: AppSpacing.sm),
        TextFormField(
          controller: controller,
          keyboardType: keyboardType,
          obscureText: obscureText,
          autofocus: autofocus,
          maxLines: obscureText ? 1 : maxLines,
          minLines: minLines,
          validator: validator,
          onChanged: onChanged,
          style: AppTypography.bodyLarge.copyWith(color: textColor),
          decoration: InputDecoration(
            filled: true,
            fillColor: fillColor,
            hintText: hint,
            hintStyle: AppTypography.bodyMedium.copyWith(color: hintColor),
            // prefixText only shows while focused; a prefix widget is always visible.
            prefixIcon: prefixIcon != null
                ? Icon(prefixIcon, color: secondary, size: 18)
                : prefixText != null
                ? Padding(
                    padding: const EdgeInsets.only(
                      left: AppSpacing.md,
                      right: AppSpacing.xs,
                    ),
                    child: Text(
                      prefixText!,
                      style: AppTypography.bodyLarge.copyWith(color: secondary),
                    ),
                  )
                : null,
            prefixIconConstraints: prefixIcon == null && prefixText != null
                ? const BoxConstraints(minWidth: 0, minHeight: 0)
                : null,
            suffixIcon: suffixIcon,
            border: OutlineInputBorder(
              borderRadius: AppBorderRadius.smallBorder,
              borderSide: BorderSide(color: borderColor),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: AppBorderRadius.smallBorder,
              borderSide: BorderSide(color: borderColor),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: AppBorderRadius.smallBorder,
              borderSide: BorderSide(color: focus, width: 1.5),
            ),
            errorBorder: const OutlineInputBorder(
              borderRadius: AppBorderRadius.smallBorder,
              borderSide: BorderSide(color: AppColors.danger),
            ),
            focusedErrorBorder: const OutlineInputBorder(
              borderRadius: AppBorderRadius.smallBorder,
              borderSide: BorderSide(color: AppColors.danger, width: 1.5),
            ),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.lg,
              vertical: AppSpacing.md,
            ),
          ),
        ),
      ],
    );
  }
}
