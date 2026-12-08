import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

/// Color palette for Cashflow.
///
/// Neutrals are a warm graphite ramp (passbook paper and ink), kept grey enough
/// that surfaces never read as a colour. Emerald is the brand and the only
/// accent: primary action, selection and the one figure that matters.
class AppColors {
  // Brand emerald
  static const Color emerald900 = Color(0xFF064E3B);
  static const Color emerald800 = Color(0xFF065F46);
  static const Color emerald700 = Color(0xFF047857);
  static const Color emerald600 = Color(0xFF059669);
  static const Color emerald500 = Color(0xFF10B981);
  static const Color emerald400 = Color(0xFF34D399);
  static const Color emerald300 = Color(0xFF6EE7B7);
  static const Color emerald200 = Color(0xFFA7F3D0);
  static const Color emerald100 = Color(0xFFD1FAE5);
  static const Color emerald50 = Color(0xFFECFDF5);

  // Backward compatibility alias
  static const Color green900 = emerald900;
  static const Color green700 = emerald700;
  static const Color green500 = emerald500;
  static const Color green100 = emerald100;
  static const Color green50 = emerald50;

  static const Color primary = emerald700;
  static const Color primaryDark = emerald900;
  static const Color primaryLight = emerald500;
  static const Color accent = emerald700;

  // Semantic and category hues, toned down to sit inside the warm ramp.
  // In chrome use them only for meaning (gain, loss, warning) or to tell
  // categories apart in charts.
  static const Color success = Color(0xFF16A34A);
  static const Color warning = Color(0xFFB7791F);
  static const Color danger = Color(0xFFD64545);
  static const Color info = Color(0xFF3F6E9E);
  static const Color purple = Color(0xFF7D6AAE);
  static const Color pink = Color(0xFFB15A7E);
  static const Color orange = Color(0xFFC0672E);

  // Light neutrals (warm graphite)
  static const Color gray900 = Color(0xFF1C1A17); // primary text
  static const Color gray800 = Color(0xFF2A2723);
  static const Color gray700 = Color(0xFF3D3933);
  static const Color gray600 = Color(0xFF57524A); // secondary text
  static const Color gray500 = Color(0xFF6E6960); // muted text and icons
  static const Color gray400 = Color(0xFF9F998F);
  static const Color gray300 = Color(0xFFCFCAC1);
  static const Color gray200 = Color(0xFFE5E1DA); // hairlines, tracks
  static const Color gray100 = Color(0xFFEFECE6); // raised
  static const Color gray50 = Color(0xFFF7F5F1); // page
  static const Color white = Color(0xFFFFFFFF);

  // Dark neutrals (warm graphite)
  static const Color darkBg = Color(0xFF141312);
  static const Color darkSurface = Color(0xFF1C1B19);
  static const Color darkSurfaceElevated = Color(0xFF262422);
  static const Color darkBorder = Color(0xFF34312D);
  static const Color darkText = Color(0xFFEEEAE3);
  static const Color darkTextSecondary = Color(0xFFA9A398);
}

/// Responsive Layout Breakpoint Constants
class AppBreakpoints {
  /// Viewports narrower than 640px are compact (mobile) layouts.
  static const double compactMaxWidth = 640.0;

  /// Viewports between 640px and 1024px are medium (tablet/compact desktop).
  static const double mediumMaxWidth = 1024.0;

  /// Readable max content constraints for dialogs and sheets on desktop web.
  static const double maxDialogWidth = 560.0;
  static const double maxModalSheetWidth = 640.0;
  static const double maxContentWidth = 1200.0;

  static bool isCompact(BuildContext context) =>
      MediaQuery.sizeOf(context).width < compactMaxWidth;

  static bool isWide(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= compactMaxWidth;

  static bool isCompactWidth(double width) => width < compactMaxWidth;
  static bool isWideWidth(double width) => width >= compactMaxWidth;
}

/// Spacing Constants (4px / 8px grid)
class AppSpacing {
  static const double xxs = 2.0;
  static const double xs = 4.0;
  static const double sm = 8.0;
  static const double md = 12.0;
  static const double lg = 16.0;
  static const double xl = 20.0;
  static const double xxl = 24.0;
  static const double xxxl = 32.0;
  static const double huge = 48.0;
}

/// Typography scale. IBM Plex Sans (set as the theme font family), whose
/// digits are tabular by default. Hierarchy comes from size and colour:
/// 400 for reading, 500 for titles and figures, 600 only for rare emphasis.
class AppTypography {
  static const String _family = 'IBMPlexSans';

  static const TextStyle displayLarge = TextStyle(
    fontFamily: _family,
    fontSize: 32,
    fontWeight: FontWeight.w500,
    height: 1.15,
  );

  static const TextStyle headlineLarge = TextStyle(
    fontFamily: _family,
    fontSize: 26,
    fontWeight: FontWeight.w500,
    height: 1.2,
  );

  static const TextStyle headlineMedium = TextStyle(
    fontFamily: _family,
    fontSize: 22,
    fontWeight: FontWeight.w500,
    height: 1.3,
  );

  static const TextStyle titleLarge = TextStyle(
    fontFamily: _family,
    fontSize: 18,
    fontWeight: FontWeight.w500,
    height: 1.35,
  );

  static const TextStyle titleMedium = TextStyle(
    fontFamily: _family,
    fontSize: 16,
    fontWeight: FontWeight.w500,
    height: 1.4,
  );

  static const TextStyle bodyLarge = TextStyle(
    fontFamily: _family,
    fontSize: 15,
    fontWeight: FontWeight.w400,
    height: 1.45,
  );

  static const TextStyle bodyMedium = TextStyle(
    fontFamily: _family,
    fontSize: 14,
    fontWeight: FontWeight.w400,
    height: 1.4,
  );

  static const TextStyle bodySmall = TextStyle(
    fontFamily: _family,
    fontSize: 12,
    fontWeight: FontWeight.w400,
    height: 1.35,
  );

  static const TextStyle labelLarge = TextStyle(
    fontFamily: _family,
    fontSize: 14,
    fontWeight: FontWeight.w500,
    height: 1.3,
  );

  static const TextStyle labelMedium = TextStyle(
    fontFamily: _family,
    fontSize: 12,
    fontWeight: FontWeight.w500,
    height: 1.3,
  );

  static const TextStyle labelSmall = TextStyle(
    fontFamily: _family,
    fontSize: 11,
    fontWeight: FontWeight.w500,
    letterSpacing: 0.1,
    height: 1.2,
  );
}

/// Border Radius Constants
class AppBorderRadius {
  static const Radius small = Radius.circular(8);
  static const Radius medium = Radius.circular(12);
  static const Radius large = Radius.circular(16);
  static const Radius xlarge = Radius.circular(20);
  static const Radius pill = Radius.circular(999);

  static const BorderRadius smallBorder = BorderRadius.all(small);
  static const BorderRadius mediumBorder = BorderRadius.all(medium);
  static const BorderRadius largeBorder = BorderRadius.all(large);
  static const BorderRadius xlargeBorder = BorderRadius.all(xlarge);
  static const BorderRadius pillBorder = BorderRadius.all(pill);
}

/// Shadows: neutral, soft and small, light theme only. Dark surfaces get
/// depth from surface steps and hairlines instead.
class AppShadows {
  static const BoxShadow subtle = BoxShadow(
    offset: Offset(0, 1),
    blurRadius: 2,
    color: Color.fromRGBO(28, 26, 23, 0.05),
  );

  static const BoxShadow level1 = BoxShadow(
    offset: Offset(0, 2),
    blurRadius: 8,
    color: Color.fromRGBO(28, 26, 23, 0.05),
  );

  static const BoxShadow level2 = BoxShadow(
    offset: Offset(0, 8),
    blurRadius: 24,
    color: Color.fromRGBO(28, 26, 23, 0.06),
  );
}

/// Component Sizes
class AppComponentSizes {
  static const double minTouchTarget = 48;
  static const double buttonHeightSmall = 36;
  static const double buttonHeightMedium = 48;
  static const double buttonHeightLarge = 54;
  static const double cardBorderMedium = 3;
}

/// Helper Formatters
class AppFormatters {
  static final NumberFormat _currencyFormatter = NumberFormat.currency(
    symbol: '₹',
    decimalDigits: 2,
  );

  static final NumberFormat _currencyNoDecimal = NumberFormat.currency(
    symbol: '₹',
    decimalDigits: 0,
  );

  static String currency(
    double amount, {
    bool hideDecimals = false,
    bool isPrivate = false,
  }) {
    if (isPrivate) return '••••••';
    if (hideDecimals || amount == amount.roundToDouble()) {
      return _currencyNoDecimal.format(amount);
    }
    return _currencyFormatter.format(amount);
  }

  static String compactCurrency(double amount, {bool isPrivate = false}) {
    if (isPrivate) return '••••';
    if (amount >= 10000000) {
      return '₹${(amount / 10000000).toStringAsFixed(1)}Cr';
    } else if (amount >= 100000) {
      return '₹${(amount / 100000).toStringAsFixed(1)}L';
    } else if (amount >= 1000) {
      return '₹${(amount / 1000).toStringAsFixed(1)}k';
    }
    return '₹${amount.toStringAsFixed(0)}';
  }

  static String date(DateTime date) {
    return DateFormat('MMM dd, yyyy').format(date);
  }

  static String monthYear(DateTime date) {
    return DateFormat('MMMM yyyy').format(date);
  }
}

/// Category Visual Registry (Icons & Colors)
class CategoryStyle {
  final IconData icon;
  final Color color;

  const CategoryStyle({required this.icon, required this.color});

  static CategoryStyle getStyle(String name) {
    final lower = name.toLowerCase().trim();
    if (lower.contains('groc') || lower.contains('supermarket')) {
      return const CategoryStyle(
        icon: Icons.shopping_basket_rounded,
        color: AppColors.emerald600,
      );
    } else if (lower.contains('din') ||
        lower.contains('food') ||
        lower.contains('eat') ||
        lower.contains('restaurant')) {
      return const CategoryStyle(
        icon: Icons.restaurant_rounded,
        color: AppColors.orange,
      );
    } else if (lower.contains('trans') ||
        lower.contains('fuel') ||
        lower.contains('cab') ||
        lower.contains('auto') ||
        lower.contains('travel')) {
      return const CategoryStyle(
        icon: Icons.directions_car_rounded,
        color: AppColors.info,
      );
    } else if (lower.contains('entertain') ||
        lower.contains('movie') ||
        lower.contains('game') ||
        lower.contains('ott')) {
      return const CategoryStyle(
        icon: Icons.movie_filter_rounded,
        color: AppColors.purple,
      );
    } else if (lower.contains('bill') ||
        lower.contains('util') ||
        lower.contains('rent') ||
        lower.contains('elec')) {
      return const CategoryStyle(
        icon: Icons.electric_bolt_rounded,
        color: AppColors.warning,
      );
    } else if (lower.contains('shop') ||
        lower.contains('cloth') ||
        lower.contains('apparel')) {
      return const CategoryStyle(
        icon: Icons.shopping_bag_rounded,
        color: AppColors.pink,
      );
    } else if (lower.contains('health') ||
        lower.contains('med') ||
        lower.contains('doc')) {
      return const CategoryStyle(
        icon: Icons.medical_services_rounded,
        color: AppColors.danger,
      );
    } else if (lower.contains('invest') ||
        lower.contains('sip') ||
        lower.contains('stock')) {
      return const CategoryStyle(
        icon: Icons.trending_up_rounded,
        color: AppColors.emerald700,
      );
    } else if (lower.contains('edu') ||
        lower.contains('course') ||
        lower.contains('book')) {
      return const CategoryStyle(
        icon: Icons.school_rounded,
        color: Color(0xFF0284C7),
      );
    } else if (lower.contains('credit') || lower.contains('card')) {
      return const CategoryStyle(
        icon: Icons.credit_card_rounded,
        color: AppColors.purple,
      );
    } else if (lower.contains('salar') ||
        lower.contains('wage') ||
        lower.contains('paycheck')) {
      return const CategoryStyle(
        icon: Icons.account_balance_wallet_rounded,
        color: AppColors.emerald600,
      );
    } else if (lower.contains('freelance') ||
        lower.contains('consult') ||
        lower.contains('gig')) {
      return const CategoryStyle(
        icon: Icons.laptop_mac_rounded,
        color: AppColors.info,
      );
    } else if (lower.contains('gift') ||
        lower.contains('reward') ||
        lower.contains('bonus')) {
      return const CategoryStyle(
        icon: Icons.card_giftcard_rounded,
        color: AppColors.pink,
      );
    } else if (lower.contains('income')) {
      return const CategoryStyle(
        icon: Icons.savings_rounded,
        color: AppColors.emerald700,
      );
    }
    return const CategoryStyle(
      icon: Icons.category_rounded,
      color: AppColors.emerald700,
    );
  }
}

/// The app theme: warm graphite surfaces, emerald as the only accent,
/// IBM Plex Sans, flat controls with hairlines instead of elevation.
class AppTheme {
  static ThemeData build(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final bg = isDark ? AppColors.darkBg : AppColors.gray50;
    final surface = isDark ? AppColors.darkSurface : AppColors.white;
    final raised = isDark ? AppColors.darkSurfaceElevated : AppColors.gray100;
    final text = isDark ? AppColors.darkText : AppColors.gray900;
    final textSecondary = isDark
        ? AppColors.darkTextSecondary
        : AppColors.gray600;
    final hairline = isDark ? AppColors.darkBorder : AppColors.gray200;
    final primary = isDark ? AppColors.emerald400 : AppColors.emerald700;
    final onPrimary = isDark ? AppColors.emerald900 : AppColors.white;
    const controlShape = RoundedRectangleBorder(
      borderRadius: AppBorderRadius.smallBorder,
    );
    const buttonText = TextStyle(
      fontFamily: 'IBMPlexSans',
      fontSize: 14,
      fontWeight: FontWeight.w500,
    );
    const buttonSize = Size(64, 44);

    final scheme =
        ColorScheme.fromSeed(
          seedColor: AppColors.emerald700,
          brightness: brightness,
        ).copyWith(
          primary: primary,
          onPrimary: onPrimary,
          secondary: primary,
          onSecondary: onPrimary,
          surface: surface,
          onSurface: text,
          onSurfaceVariant: textSecondary,
          surfaceTint: Colors.transparent,
          surfaceContainerLowest: surface,
          surfaceContainerLow: surface,
          surfaceContainer: surface,
          surfaceContainerHigh: raised,
          surfaceContainerHighest: raised,
          outline: isDark ? AppColors.gray600 : AppColors.gray300,
          outlineVariant: hairline,
          error: AppColors.danger,
        );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      fontFamily: 'IBMPlexSans',
      colorScheme: scheme,
      scaffoldBackgroundColor: bg,
      appBarTheme: AppBarTheme(
        backgroundColor: bg,
        foregroundColor: text,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: AppTypography.titleLarge.copyWith(
          color: text,
          fontFamily: 'IBMPlexSans',
        ),
      ),
      cardTheme: CardThemeData(
        color: surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: AppBorderRadius.largeBorder,
          side: BorderSide(color: hairline),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: AppBorderRadius.xlargeBorder,
        ),
        constraints: const BoxConstraints(
          maxWidth: AppBreakpoints.maxDialogWidth,
        ),
      ),
      dividerTheme: DividerThemeData(color: hairline, thickness: 1),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        constraints: const BoxConstraints(
          maxWidth: AppBreakpoints.maxModalSheetWidth,
        ),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          elevation: 0,
          shadowColor: Colors.transparent,
          minimumSize: buttonSize,
          shape: controlShape,
          textStyle: buttonText,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: buttonSize,
          shape: controlShape,
          textStyle: buttonText,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: text,
          minimumSize: buttonSize,
          shape: controlShape,
          side: BorderSide(
            color: isDark ? AppColors.gray700 : AppColors.gray300,
          ),
          textStyle: buttonText,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(shape: controlShape, textStyle: buttonText),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: raised,
        border: OutlineInputBorder(
          borderRadius: AppBorderRadius.smallBorder,
          borderSide: BorderSide(color: hairline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: AppBorderRadius.smallBorder,
          borderSide: BorderSide(color: hairline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: AppBorderRadius.smallBorder,
          borderSide: BorderSide(color: primary, width: 1.5),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? (isDark ? AppColors.darkSurfaceElevated : AppColors.emerald50)
                : Colors.transparent,
          ),
          foregroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected) ? primary : text,
          ),
          side: WidgetStatePropertyAll(BorderSide(color: hairline)),
          textStyle: const WidgetStatePropertyAll(buttonText),
        ),
        selectedIcon: const SizedBox.shrink(),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: raised,
        side: BorderSide(color: hairline),
        shape: const RoundedRectangleBorder(
          borderRadius: AppBorderRadius.smallBorder,
        ),
        labelStyle: AppTypography.labelMedium.copyWith(color: text),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark
            ? AppColors.darkSurfaceElevated
            : AppColors.gray900,
        contentTextStyle: AppTypography.bodyMedium.copyWith(
          color: isDark ? AppColors.darkText : AppColors.white,
        ),
        shape: const RoundedRectangleBorder(
          borderRadius: AppBorderRadius.smallBorder,
        ),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: isDark ? AppColors.darkSurfaceElevated : AppColors.gray900,
          borderRadius: const BorderRadius.all(Radius.circular(6)),
        ),
        textStyle: AppTypography.bodySmall.copyWith(
          color: isDark ? AppColors.darkText : AppColors.white,
        ),
      ),
    );
  }
}
