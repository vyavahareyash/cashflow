import 'package:flutter/material.dart';
import 'package:cashflow/components/walkthrough/walkthrough_constants.dart';
import 'package:cashflow/components/walkthrough/walkthrough_keys.dart';
import 'package:cashflow/theme/theme_constants.dart';

/// Full-screen interactive spotlight overlay that highlights live UI widgets,
/// explains them with a floating tooltip card, and allows step-by-step navigation.
class WalkthroughSpotlightOverlay extends StatefulWidget {
  final int currentStepIndex;
  final VoidCallback onNext;
  final VoidCallback onPrevious;
  final VoidCallback onExit;
  final VoidCallback onFinish;

  const WalkthroughSpotlightOverlay({
    super.key,
    required this.currentStepIndex,
    required this.onNext,
    required this.onPrevious,
    required this.onExit,
    required this.onFinish,
  });

  @override
  State<WalkthroughSpotlightOverlay> createState() =>
      _WalkthroughSpotlightOverlayState();
}

class _WalkthroughSpotlightOverlayState
    extends State<WalkthroughSpotlightOverlay> {
  Rect? _targetRect;

  @override
  void initState() {
    super.initState();
    _resolveTargetRect();
  }

  @override
  void didUpdateWidget(WalkthroughSpotlightOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentStepIndex != widget.currentStepIndex) {
      _resolveTargetRect();
    }
  }

  void _resolveTargetRect({int attempt = 0}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.currentStepIndex >= kSpotlightSteps.length) return;

      final step = kSpotlightSteps[widget.currentStepIndex];
      final key = WalkthroughKeys.keyForTarget(step.targetId);

      if (key?.currentContext != null) {
        final renderBox = key!.currentContext!.findRenderObject() as RenderBox?;
        if (renderBox != null && renderBox.hasSize) {
          final offset = renderBox.localToGlobal(Offset.zero);
          final rect = offset & renderBox.size;
          setState(() {
            _targetRect = rect;
          });
          return;
        }
      }

      // Retry only if key exists in element tree but renderObject hasn't laid out yet
      if (attempt < 2 && key?.currentContext != null) {
        Future.delayed(const Duration(milliseconds: 50), () {
          if (mounted) _resolveTargetRect(attempt: attempt + 1);
        });
      } else {
        // Fallback to center spotlight if target widget is not mounted or already tried
        final size = MediaQuery.of(context).size;
        setState(() {
          _targetRect = Rect.fromCenter(
            center: Offset(size.width / 2, size.height * 0.35),
            width: size.width * 0.85,
            height: 120,
          );
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final size = MediaQuery.of(context).size;
    final currentStep = kSpotlightSteps[widget.currentStepIndex];
    final isLastStep = widget.currentStepIndex == kSpotlightSteps.length - 1;

    return Stack(
      children: [
        // Touch blocker and cut-out painter
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {}, // Blocks touches behind the overlay
            child: CustomPaint(
              painter: _SpotlightPainter(
                targetRect: _targetRect,
                outlineColor: _accent(isDark),
              ),
            ),
          ),
        ),

        // Top Demo Mode Banner
        SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg,
                vertical: AppSpacing.sm,
              ),
              child: _buildDemoBanner(isDark),
            ),
          ),
        ),

        // Floating Tooltip Card
        if (_targetRect != null)
          _buildFloatingTooltip(
            context,
            step: currentStep,
            isLastStep: isLastStep,
            isDark: isDark,
            screenSize: size,
          ),
      ],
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

  static BoxDecoration _cardDecoration(bool isDark) => BoxDecoration(
    color: isDark ? AppColors.darkSurface : AppColors.white,
    borderRadius: AppBorderRadius.largeBorder,
    border: Border.all(
      color: isDark ? AppColors.darkBorder : AppColors.gray200,
    ),
    boxShadow: isDark ? null : const [AppShadows.subtle],
  );

  Widget _buildDemoBanner(bool isDark) {
    return Container(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.sm,
        AppSpacing.sm,
        AppSpacing.sm,
      ),
      decoration: _cardDecoration(isDark),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.explore_outlined, size: 16, color: _mutedText(isDark)),
          const SizedBox(width: AppSpacing.sm),
          Flexible(
            child: Text(
              'Walkthrough demo mode — your data is preserved',
              style: AppTypography.labelSmall.copyWith(
                color: _secondaryText(isDark),
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          GestureDetector(
            key: const Key('walkthrough_exit_banner_button'),
            onTap: widget.onExit,
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.xs),
              child: Icon(
                Icons.close_rounded,
                size: 16,
                color: _secondaryText(isDark),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFloatingTooltip(
    BuildContext context, {
    required SpotlightStep step,
    required bool isLastStep,
    required bool isDark,
    required Size screenSize,
  }) {
    final rect = _targetRect!;
    const cardHeight = 220.0;
    const margin = 16.0;

    // Determine whether to place tooltip below or above the target rect
    final spaceBelow = screenSize.height - rect.bottom;
    final placeBelow = spaceBelow >= cardHeight || spaceBelow > rect.top;

    final topPosition = placeBelow
        ? (rect.bottom + 14).clamp(
            margin,
            screenSize.height - cardHeight - margin,
          )
        : (rect.top - cardHeight - 14).clamp(
            margin,
            screenSize.height - cardHeight - margin,
          );

    final primaryStyle = ElevatedButton.styleFrom(
      backgroundColor: _accent(isDark),
      foregroundColor: isDark ? AppColors.darkBg : AppColors.white,
    );

    return Positioned(
      top: topPosition,
      left: margin,
      right: margin,
      child: Material(
        color: Colors.transparent,
        child: Container(
          padding: const EdgeInsets.all(AppSpacing.xl),
          decoration: _cardDecoration(isDark),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Section and step indicator
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '${step.badgeText} · ${widget.currentStepIndex + 1} of ${kSpotlightSteps.length}',
                    style: AppTypography.labelSmall.copyWith(
                      color: _mutedText(isDark),
                    ),
                  ),
                  TextButton(
                    key: const Key('walkthrough_exit_tour_button'),
                    onPressed: widget.onExit,
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      foregroundColor: _secondaryText(isDark),
                      padding: EdgeInsets.zero,
                    ),
                    child: const Text('Exit tour'),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),

              // Title
              Text(
                step.title,
                style: AppTypography.titleMedium.copyWith(
                  color: _primaryText(isDark),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),

              // Description
              Text(
                step.description,
                style: AppTypography.bodySmall.copyWith(
                  height: 1.45,
                  color: _secondaryText(isDark),
                ),
              ),
              const SizedBox(height: AppSpacing.lg),

              // Navigation Buttons: Back / Next or Finish
              Row(
                children: [
                  if (widget.currentStepIndex > 0)
                    TextButton(
                      key: const Key('walkthrough_tour_prev_button'),
                      onPressed: widget.onPrevious,
                      style: TextButton.styleFrom(
                        foregroundColor: _secondaryText(isDark),
                      ),
                      child: const Text('Back'),
                    )
                  else
                    const Spacer(),
                  if (widget.currentStepIndex > 0) const Spacer(),
                  if (isLastStep)
                    ElevatedButton.icon(
                      key: const Key('walkthrough_tour_finish_button'),
                      onPressed: widget.onFinish,
                      icon: const Icon(Icons.check_rounded, size: 16),
                      label: const Text('Finish tour'),
                      style: primaryStyle,
                    )
                  else
                    ElevatedButton.icon(
                      key: const Key('walkthrough_tour_next_button'),
                      onPressed: widget.onNext,
                      iconAlignment: IconAlignment.end,
                      icon: const Icon(Icons.arrow_forward_rounded, size: 16),
                      label: const Text('Next step'),
                      style: primaryStyle,
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SpotlightPainter extends CustomPainter {
  final Rect? targetRect;
  final Color outlineColor;

  _SpotlightPainter({required this.targetRect, required this.outlineColor});

  @override
  void paint(Canvas canvas, Size size) {
    final backgroundPaint = Paint()
      ..color = AppColors.gray900.withValues(alpha: 0.72)
      ..style = PaintingStyle.fill;

    final screenRect = Rect.fromLTWH(0, 0, size.width, size.height);

    if (targetRect == null) {
      canvas.drawRect(screenRect, backgroundPaint);
      return;
    }

    // Cutout with padding and rounded corners
    final inflated = targetRect!.inflate(6);
    final cutoutRRect = RRect.fromRectAndRadius(
      inflated,
      AppBorderRadius.large,
    );

    final path = Path()
      ..addRect(screenRect)
      ..addRRect(cutoutRRect)
      ..fillType = PathFillType.evenOdd;

    canvas.drawPath(path, backgroundPaint);

    // Steady outline marking the highlighted target
    final outlinePaint = Paint()
      ..color = outlineColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;

    canvas.drawRRect(cutoutRRect, outlinePaint);
  }

  @override
  bool shouldRepaint(_SpotlightPainter oldDelegate) {
    return oldDelegate.targetRect != targetRect ||
        oldDelegate.outlineColor != outlineColor;
  }
}
