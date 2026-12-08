import 'package:flutter/material.dart';
import 'package:cashflow/components/walkthrough/walkthrough_constants.dart';
import 'package:cashflow/theme/theme_constants.dart';

/// Modal dialog presenting the 5 core financial and architectural concepts of Cashflow
/// through a swipeable card deck carousel.
class WalkthroughConceptCarousel extends StatefulWidget {
  final VoidCallback onTakeTour;
  final VoidCallback onFinish;
  final VoidCallback onSkip;

  const WalkthroughConceptCarousel({
    super.key,
    required this.onTakeTour,
    required this.onFinish,
    required this.onSkip,
  });

  /// Displays the concept carousel in an adaptive dialog.
  static Future<void> show(
    BuildContext context, {
    required VoidCallback onTakeTour,
    required VoidCallback onFinish,
    required VoidCallback onSkip,
  }) {
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => WalkthroughConceptCarousel(
        onTakeTour: () {
          Navigator.of(dialogContext).pop();
          onTakeTour();
        },
        onFinish: () {
          Navigator.of(dialogContext).pop();
          onFinish();
        },
        onSkip: () {
          Navigator.of(dialogContext).pop();
          onSkip();
        },
      ),
    );
  }

  @override
  State<WalkthroughConceptCarousel> createState() =>
      _WalkthroughConceptCarouselState();
}

class _WalkthroughConceptCarouselState
    extends State<WalkthroughConceptCarousel> {
  late final PageController _pageController;
  int _currentPage = 0;

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _nextPage() {
    if (_currentPage < kWalkthroughConcepts.length - 1) {
      _pageController.animateToPage(
        _currentPage + 1,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _prevPage() {
    if (_currentPage > 0) {
      _pageController.animateToPage(
        _currentPage - 1,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final size = MediaQuery.of(context).size;
    final isSmallScreen = size.height < 680;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) widget.onSkip();
      },
      child: Dialog(
        insetPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.xxl,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: AppBorderRadius.xlargeBorder,
          side: BorderSide(
            color: isDark ? AppColors.darkBorder : AppColors.gray200,
          ),
        ),
        backgroundColor: isDark ? AppColors.darkSurface : AppColors.white,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 420,
            maxHeight: isSmallScreen ? 430 : 470,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Header Row: Step counter + Skip Button
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.xl,
                  AppSpacing.md,
                  AppSpacing.sm,
                  0,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Step ${_currentPage + 1} of ${kWalkthroughConcepts.length}',
                      style: AppTypography.labelSmall.copyWith(
                        color: _mutedText(isDark),
                      ),
                    ),
                    TextButton(
                      key: const Key('walkthrough_skip_button'),
                      onPressed: widget.onSkip,
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        foregroundColor: _secondaryText(isDark),
                      ),
                      child: const Text('Skip'),
                    ),
                  ],
                ),
              ),

              // PageView Content
              Expanded(
                child: PageView.builder(
                  key: const Key('walkthrough_concept_page_view'),
                  controller: _pageController,
                  itemCount: kWalkthroughConcepts.length,
                  onPageChanged: (index) {
                    setState(() => _currentPage = index);
                  },
                  itemBuilder: (context, index) {
                    final concept = kWalkthroughConcepts[index];
                    return _buildConceptSlide(concept, isDark: isDark);
                  },
                ),
              ),

              Divider(
                height: 1,
                color: isDark ? AppColors.darkBorder : AppColors.gray200,
              ),

              // Footer Controls: Dots + Back / Next / Action Buttons
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.xl,
                  AppSpacing.md,
                  AppSpacing.xl,
                  AppSpacing.lg,
                ),
                child: _buildFooterControls(isDark),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static Color _primaryText(bool isDark) =>
      isDark ? AppColors.darkText : AppColors.gray900;

  static Color _secondaryText(bool isDark) =>
      isDark ? AppColors.darkTextSecondary : AppColors.gray600;

  static Color _mutedText(bool isDark) =>
      isDark ? AppColors.darkTextSecondary : AppColors.gray500;

  static Color _accent(bool isDark) =>
      isDark ? AppColors.emerald400 : AppColors.emerald700;

  Widget _buildConceptSlide(
    WalkthroughConcept concept, {
    required bool isDark,
  }) {
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.xl,
        vertical: AppSpacing.xs,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Concept tag with its icon
          Row(
            children: [
              Icon(concept.icon, size: 16, color: _mutedText(isDark)),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  concept.tag,
                  style: AppTypography.labelSmall.copyWith(
                    color: _mutedText(isDark),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),

          // Title
          Text(
            concept.title,
            style: AppTypography.titleLarge.copyWith(
              color: _primaryText(isDark),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),

          // Description
          Text(
            concept.description,
            style: AppTypography.bodyMedium.copyWith(
              color: _secondaryText(isDark),
            ),
          ),
          const SizedBox(height: AppSpacing.md),

          // Formula (if provided)
          if (concept.formula != null) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.sm,
              ),
              decoration: BoxDecoration(
                color: isDark
                    ? AppColors.darkSurfaceElevated
                    : AppColors.gray50,
                borderRadius: AppBorderRadius.smallBorder,
                border: Border.all(
                  color: isDark ? AppColors.darkBorder : AppColors.gray200,
                ),
              ),
              child: Text(
                concept.formula!,
                style: AppTypography.labelMedium.copyWith(
                  fontWeight: FontWeight.w500,
                  color: _primaryText(isDark),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
          ],

          // Key Bullet Points
          ...concept.bulletPoints.map(
            (bullet) => Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.xxs),
                    child: Icon(
                      Icons.check_rounded,
                      size: 16,
                      color: _mutedText(isDark),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      bullet,
                      style: AppTypography.bodySmall.copyWith(
                        color: _secondaryText(isDark),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFooterControls(bool isDark) {
    final isLastPage = _currentPage == kWalkthroughConcepts.length - 1;
    final primaryStyle = ElevatedButton.styleFrom(
      backgroundColor: _accent(isDark),
      foregroundColor: isDark ? AppColors.darkBg : AppColors.white,
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Dots Indicator
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: List.generate(kWalkthroughConcepts.length, (index) {
            final isSelected = _currentPage == index;
            return AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              margin: const EdgeInsets.symmetric(horizontal: AppSpacing.xxs),
              width: isSelected ? 16 : 6,
              height: 6,
              decoration: BoxDecoration(
                color: isSelected
                    ? _accent(isDark)
                    : (isDark ? AppColors.darkBorder : AppColors.gray200),
                borderRadius: AppBorderRadius.pillBorder,
              ),
            );
          }),
        ),
        const SizedBox(height: AppSpacing.md),

        if (!isLastPage) ...[
          // Intermediate Pages: Back / Next
          Row(
            children: [
              if (_currentPage > 0)
                TextButton(
                  onPressed: _prevPage,
                  style: TextButton.styleFrom(
                    foregroundColor: _secondaryText(isDark),
                  ),
                  child: const Text('Back'),
                )
              else
                const Spacer(),
              if (_currentPage > 0) const Spacer(),
              ElevatedButton.icon(
                key: const Key('walkthrough_next_button'),
                onPressed: _nextPage,
                iconAlignment: IconAlignment.end,
                icon: const Icon(Icons.arrow_forward_rounded, size: 16),
                label: const Text('Next'),
                style: primaryStyle,
              ),
            ],
          ),
        ] else ...[
          // Final Slide: Two distinct options
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  key: const Key('walkthrough_explore_button'),
                  onPressed: widget.onFinish,
                  child: const Text('Explore app'),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: ElevatedButton(
                  key: const Key('walkthrough_take_tour_button'),
                  onPressed: widget.onTakeTour,
                  style: primaryStyle,
                  child: const Text('Screen tour'),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
