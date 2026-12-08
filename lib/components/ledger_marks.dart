import 'package:flutter/material.dart';

import '../theme/theme_constants.dart';

/// The Cashflow mark: a solid emerald tile holding a ledger total, one figure
/// line over the accountant's double rule.
class CashflowMark extends StatelessWidget {
  final double size;

  const CashflowMark({super.key, this.size = 28});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: AppColors.emerald700,
        borderRadius: BorderRadius.circular(size * 0.25),
      ),
      child: CustomPaint(painter: _MarkPainter()),
    );
  }
}

class _MarkPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final paint = Paint()..color = Colors.white;
    final left = s * 0.25;
    final right = s * 0.75;
    final bar = s * 0.09;
    final thin = s * 0.045;
    // Figure line, right-aligned like an amount in a ledger column.
    canvas.drawRRect(
      RRect.fromLTRBR(
        s * 0.42,
        s * 0.30,
        right,
        s * 0.30 + bar,
        Radius.circular(bar / 2),
      ),
      paint,
    );
    // Double rule under the total.
    canvas.drawRect(Rect.fromLTWH(left, s * 0.56, right - left, thin), paint);
    canvas.drawRect(Rect.fromLTWH(left, s * 0.66, right - left, thin), paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Signature detail: the accountant's double rule drawn under a total.
/// Use only under the Safe-to-Spend figure and section totals.
class DoubleRule extends StatelessWidget {
  final double width;
  final Color? color;

  const DoubleRule({super.key, this.width = 48, this.color});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final c =
        color ?? (isDark ? AppColors.darkTextSecondary : AppColors.gray400);
    final line = Container(width: width, height: 1, color: c);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [line, const SizedBox(height: 2), line],
    );
  }
}
