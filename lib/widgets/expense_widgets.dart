import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';
import '../components/atoms/app_button.dart';
import '../components/atoms/app_icon.dart';
import '../components/organisms/app_bottom_navigation.dart';
import '../core/constants/app_colors.dart';
import '../core/constants/app_typography.dart';
import '../models/expense_models.dart';

/// Shared bottom navigation bar pinned to the "Trips" tab (index 1)
/// across all expense screens.
class ExpensesBottomNav extends StatelessWidget {
  const ExpensesBottomNav({super.key});

  @override
  Widget build(BuildContext context) {
    return const AppBottomNavigation(currentIndex: 1);
  }
}

/// Top bar matching the Figma expense screens: white background, back arrow,
/// bold dark title, optional trailing widget, and a crisp 1.2px ink divider.
class ExpenseTopBar extends StatelessWidget implements PreferredSizeWidget {
  final String title;
  final VoidCallback? onBack;
  final Widget? leading;
  final Widget? titleWidget;
  final List<Widget>? actions;

  const ExpenseTopBar({
    super.key,
    required this.title,
    this.onBack,
    this.leading,
    this.titleWidget,
    this.actions,
  });

  @override
  Size get preferredSize => const Size.fromHeight(58.0);

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.white,
      child: SafeArea(
        bottom: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: 56,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
                  children: [
                    leading ??
                        IconButton(
                          icon: const Icon(
                            Iconsax.arrow_left,
                            color: AppColors.secondaryDark,
                            size: 22,
                          ),
                          onPressed:
                              onBack ?? () => Navigator.of(context).maybePop(),
                          splashRadius: 22,
                        ),
                    const SizedBox(width: 4),
                    Expanded(
                      child:
                          titleWidget ??
                          Text(
                            title,
                            style: AppTypography.topBarTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                    ),
                    if (actions != null) ...[
                      ...actions!,
                      const SizedBox(width: 8),
                    ],
                  ],
                ),
              ),
            ),
            const Divider(
              height: AppTypography.topBarDividerThickness,
              thickness: AppTypography.topBarDividerThickness,
              color: AppTypography.topBarDividerColor,
            ),
          ],
        ),
      ),
    );
  }
}

/// Rounded square hard-shadow icon button (used for `<`, `>`, and `×` close).
class HardShadowSquareButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;
  final Color backgroundColor;
  final Color iconColor;
  final double size;
  final double iconSize;
  final bool muted;

  const HardShadowSquareButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.backgroundColor = AppColors.secondaryLight,
    this.iconColor = AppColors.secondaryDark,
    this.size = 38,
    this.iconSize = 20,
    this.muted = false,
  });

  @override
  Widget build(BuildContext context) {
    final borderColor = muted ? AppColors.shayne : AppColors.secondaryDark;
    return GestureDetector(
      onTap: muted ? null : onTap,
      child: Opacity(
        opacity: muted ? 0.55 : 1.0,
        child: Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: backgroundColor,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: borderColor, width: 1.8),
            boxShadow: [
              BoxShadow(
                color: borderColor,
                offset: const Offset(0, 3),
                blurRadius: 0,
              ),
            ],
          ),
          child: Icon(icon, size: iconSize, color: iconColor),
        ),
      ),
    );
  }
}

class ExpenseToolbarChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool muted;
  final bool highlighted;

  const ExpenseToolbarChip({
    super.key,
    required this.icon,
    required this.label,
    this.onTap,
    this.muted = false,
    this.highlighted = false,
  });

  @override
  Widget build(BuildContext context) {
    final fg = muted
        ? AppColors.shayne
        : (highlighted ? AppColors.white : AppColors.secondaryDark);
    final bg = highlighted ? AppColors.primaryNavy : const Color(0xFFE0DDE8);
    final border = muted ? AppColors.shayne : AppColors.secondaryDark;

    return GestureDetector(
      onTap: muted ? null : onTap,
      child: Opacity(
        opacity: muted ? 0.65 : 1.0,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(7),
            border: Border.all(color: border, width: 1.2),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: fg),
              const SizedBox(width: 5),
              Text(
                label,
                style: AppTypography.caption.copyWith(
                  color: fg,
                  fontWeight: FontWeight.w700,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Dashed-border "+ Add Expense" button matching Figma 10.02.
class DashedAddExpenseButton extends StatelessWidget {
  final VoidCallback onTap;
  final String label;

  const DashedAddExpenseButton({
    super.key,
    required this.onTap,
    this.label = 'Add Expense',
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: CustomPaint(
        painter: _DashedRoundedRectPainter(
          color: AppColors.shayne,
          strokeWidth: 1.6,
          radius: 14,
          dashWidth: 6,
          dashSpace: 4,
        ),
        child: Container(
          height: 54,
          width: double.infinity,
          decoration: BoxDecoration(
            color: AppColors.secondaryLight.withValues(alpha: 0.75),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Iconsax.add, color: AppColors.carla, size: 20),
              const SizedBox(width: 8),
              Text(
                label,
                style: AppTypography.buttonMedium.copyWith(
                  color: AppColors.carla,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DashedRoundedRectPainter extends CustomPainter {
  final Color color;
  final double strokeWidth;
  final double radius;
  final double dashWidth;
  final double dashSpace;

  const _DashedRoundedRectPainter({
    required this.color,
    required this.strokeWidth,
    required this.radius,
    required this.dashWidth,
    required this.dashSpace,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke;

    final rrect = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        strokeWidth / 2,
        strokeWidth / 2,
        size.width - strokeWidth,
        size.height - strokeWidth,
      ),
      Radius.circular(radius),
    );
    final path = Path()..addRRect(rrect);
    for (final metric in path.computeMetrics()) {
      double distance = 0;
      while (distance < metric.length) {
        final next = math.min(distance + dashWidth, metric.length);
        canvas.drawPath(metric.extractPath(distance, next), paint);
        distance += dashWidth + dashSpace;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedRoundedRectPainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.strokeWidth != strokeWidth ||
        oldDelegate.radius != radius;
  }
}

/// Renders each [ExpenseCategory] icon matching the Figma 10.02–10.04 artwork,
/// including the 2×2 four-dot grid for `Other` and cloche/food glyph for `Food`.
class ExpenseCategoryGlyph extends StatelessWidget {
  final ExpenseCategory category;
  final Color color;
  final double size;

  const ExpenseCategoryGlyph({
    super.key,
    required this.category,
    required this.color,
    this.size = 34,
  });

  @override
  Widget build(BuildContext context) {
    if (category == ExpenseCategory.other) {
      final dotSize = size * 0.27;
      final gap = size * 0.18;
      return SizedBox(
        width: size,
        height: size,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _dot(dotSize),
                  SizedBox(width: gap),
                  _dot(dotSize),
                ],
              ),
              SizedBox(height: gap),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _dot(dotSize),
                  SizedBox(width: gap),
                  _dot(dotSize),
                ],
              ),
            ],
          ),
        ),
      );
    }

    if (category == ExpenseCategory.food) {
      return SizedBox(
        width: size,
        height: size,
        child: CustomPaint(painter: _FoodClochePainter(color: color)),
      );
    }

    return AppIcon(category.icon, color: color, size: size);
  }

  Widget _dot(double diameter) {
    return Container(
      width: diameter,
      height: diameter,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}

class _FoodClochePainter extends CustomPainter {
  final Color color;

  const _FoodClochePainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    final w = size.width;
    final h = size.height;

    // Top dome (split into left & right segments matching Figma Food glyph)
    final domeRect = Rect.fromLTWH(w * 0.22, h * 0.16, w * 0.56, h * 0.44);
    final leftDome = Path()
      ..moveTo(w * 0.22, h * 0.38)
      ..arcTo(domeRect, math.pi, math.pi * 0.52, false)
      ..lineTo(w * 0.44, h * 0.38)
      ..close();
    canvas.drawPath(leftDome, paint);

    final rightDome = Path()
      ..moveTo(w * 0.52, h * 0.20)
      ..arcTo(domeRect, -math.pi * 0.36, math.pi * 0.36, false)
      ..lineTo(w * 0.56, h * 0.38)
      ..close();
    canvas.drawPath(rightDome, paint);

    // Lower rounded bowl with horizontal slot cutout
    final bowlPath = Path()..fillType = PathFillType.evenOdd;
    bowlPath.addRRect(
      RRect.fromRectAndCorners(
        Rect.fromLTWH(w * 0.14, h * 0.44, w * 0.72, h * 0.40),
        topLeft: Radius.circular(w * 0.14),
        topRight: Radius.circular(w * 0.14),
        bottomLeft: Radius.circular(w * 0.20),
        bottomRight: Radius.circular(w * 0.20),
      ),
    );
    bowlPath.addRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.35, h * 0.58, w * 0.30, h * 0.08),
        Radius.circular(w * 0.04),
      ),
    );
    canvas.drawPath(bowlPath, paint);
  }

  @override
  bool shouldRepaint(covariant _FoodClochePainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Two-tone wallet icon matching Figma 10.01, 10.07, and 10.08.
class ExpenseWalletGlyph extends StatelessWidget {
  final double size;
  final Color bodyColor;
  final Color? flapColor;
  final bool showPlusBadge;
  final Color badgeBorderColor;

  const ExpenseWalletGlyph({
    super.key,
    this.size = 86,
    this.bodyColor = AppColors.white,
    this.flapColor,
    this.showPlusBadge = false,
    this.badgeBorderColor = AppColors.primaryOrange,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _TwoToneWalletPainter(
          bodyColor: bodyColor,
          flapColor: flapColor ?? bodyColor.withValues(alpha: 0.55),
          showPlusBadge: showPlusBadge,
          badgeBorderColor: badgeBorderColor,
        ),
      ),
    );
  }
}

class _TwoToneWalletPainter extends CustomPainter {
  final Color bodyColor;
  final Color flapColor;
  final bool showPlusBadge;
  final Color badgeBorderColor;

  const _TwoToneWalletPainter({
    required this.bodyColor,
    required this.flapColor,
    required this.showPlusBadge,
    required this.badgeBorderColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final flapPaint = Paint()
      ..color = flapColor
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    // Top semi-transparent flap / coin arch
    if (showPlusBadge) {
      final arch = Path()
        ..moveTo(w * 0.29, h * 0.24)
        ..quadraticBezierTo(w * 0.50, h * 0.04, w * 0.71, h * 0.24)
        ..close();
      canvas.drawPath(
        arch,
        Paint()
          ..color = bodyColor
          ..style = PaintingStyle.fill
          ..isAntiAlias = true,
      );
    } else {
      final flap = Path()
        ..moveTo(w * 0.14, h * 0.25)
        ..quadraticBezierTo(w * 0.18, h * 0.14, w * 0.34, h * 0.14)
        ..lineTo(w * 0.62, h * 0.14)
        ..quadraticBezierTo(w * 0.72, h * 0.14, w * 0.74, h * 0.22)
        ..lineTo(w * 0.14, h * 0.22)
        ..close();
      canvas.drawPath(flap, flapPaint);
    }

    final bodyPaint = Paint()
      ..color = bodyColor
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    // Main wallet body with clasp cutout on right and horizontal slot on left
    final bodyPath = Path()..fillType = PathFillType.evenOdd;
    bodyPath.addRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.12, h * 0.27, w * 0.74, h * 0.58),
        Radius.circular(w * 0.18),
      ),
    );
    // Clasp recess on right edge
    bodyPath.addRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.62, h * 0.42, w * 0.30, h * 0.28),
        Radius.circular(w * 0.14),
      ),
    );
    if (!showPlusBadge) {
      // Horizontal slot bar cutout inside upper-left of wallet
      bodyPath.addRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(w * 0.26, h * 0.42, w * 0.28, h * 0.065),
          Radius.circular(w * 0.035),
        ),
      );
    }
    if (showPlusBadge) {
      // Circular cutout for bottom-left plus badge
      bodyPath.addOval(
        Rect.fromCircle(center: Offset(w * 0.25, h * 0.74), radius: w * 0.22),
      );
    }
    canvas.drawPath(bodyPath, bodyPaint);

    // Clasp button tab inside right recess
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.68, h * 0.47, w * 0.24, h * 0.18),
        Radius.circular(w * 0.08),
      ),
      bodyPaint,
    );

    if (showPlusBadge) {
      final center = Offset(w * 0.25, h * 0.74);
      final badgeRadius = w * 0.175;
      final badgePath = Path()..fillType = PathFillType.evenOdd;
      badgePath.addOval(Rect.fromCircle(center: center, radius: badgeRadius));
      // Plus cutout inside badge
      final barLen = badgeRadius * 0.95;
      final barThick = badgeRadius * 0.30;
      badgePath.addRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: center, width: barLen, height: barThick),
          Radius.circular(barThick / 2),
        ),
      );
      badgePath.addRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: center, width: barThick, height: barLen),
          Radius.circular(barThick / 2),
        ),
      );
      canvas.drawPath(badgePath, bodyPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _TwoToneWalletPainter oldDelegate) {
    return oldDelegate.bodyColor != bodyColor ||
        oldDelegate.flapColor != flapColor ||
        oldDelegate.showPlusBadge != showPlusBadge;
  }
}

/// Orange hexagon exclamation badge matching Figma 10.11 & 10.12.
class HexagonAlertBadge extends StatelessWidget {
  final Color color;
  final IconData icon;
  final double size;

  const HexagonAlertBadge({
    super.key,
    this.color = AppColors.primaryOrange,
    this.icon = Icons.priority_high_rounded,
    this.size = 76,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: Size(size, size),
            painter: _HexagonPainter(color: color),
          ),
          Icon(icon, color: AppColors.white, size: size * 0.48),
        ],
      ),
    );
  }
}

class _HexagonPainter extends CustomPainter {
  final Color color;
  const _HexagonPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    final cx = size.width / 2;
    final cy = size.height / 2;
    final r = size.width * 0.46;

    final points = <Offset>[];
    for (int i = 0; i < 6; i++) {
      final angle = (math.pi / 3) * i - math.pi / 2;
      points.add(Offset(cx + r * math.cos(angle), cy + r * math.sin(angle)));
    }

    final path = Path();
    const cornerRatio = 0.2;
    for (int i = 0; i < 6; i++) {
      final prev = points[(i + 5) % 6];
      final curr = points[i];
      final next = points[(i + 1) % 6];
      final start = Offset.lerp(curr, prev, cornerRatio)!;
      final end = Offset.lerp(curr, next, cornerRatio)!;
      if (i == 0) {
        path.moveTo(start.dx, start.dy);
      } else {
        path.lineTo(start.dx, start.dy);
      }
      path.quadraticBezierTo(curr.dx, curr.dy, end.dx, end.dy);
    }
    path.close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _HexagonPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Shows the Delete Expense (single, 10.12) or Delete Expenses (multiple, 10.11)
/// confirmation bottom sheet matching Figma.
Future<bool> showDeleteExpenseSheet(
  BuildContext context, {
  required int count,
  String? singleExpenseName,
}) async {
  final isMultiple = count > 1;
  final title = isMultiple ? 'Delete Expenses' : 'Delete Expense';
  final description = isMultiple
      ? 'The selected expenses will be permanently removed from this trip, including their individual split details. This action cannot be undone.'
      : '${singleExpenseName ?? 'This expense'} will be permanently removed from this trip, including its associated split details. This action cannot be undone.';

  final result = await showModalBottomSheet<bool>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (sheetContext) {
      return Container(
        decoration: const BoxDecoration(
          color: AppColors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          border: Border(
            top: BorderSide(color: AppColors.secondaryDark, width: 2),
            left: BorderSide(color: AppColors.secondaryDark, width: 2),
            right: BorderSide(color: AppColors.secondaryDark, width: 2),
          ),
        ),
        padding: const EdgeInsets.fromLTRB(22, 12, 22, 28),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Drag handle
              Container(
                width: 46,
                height: 4.5,
                decoration: BoxDecoration(
                  color: AppColors.secondaryDark,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              const SizedBox(height: 12),
              // Overlapping top-right close button and centered hexagon badge matching Figma 10.11 & 10.12
              SizedBox(
                width: double.infinity,
                child: Stack(
                  alignment: Alignment.topCenter,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: HexagonAlertBadge(size: 84),
                    ),
                    Positioned(
                      top: 0,
                      right: 0,
                      child: HardShadowSquareButton(
                        icon: Iconsax.close_circle,
                        backgroundColor: AppColors.white,
                        size: 36,
                        iconSize: 20,
                        onTap: () => Navigator.of(sheetContext).pop(false),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Text(
                title,
                style: AppTypography.h2.copyWith(
                  color: AppColors.secondaryDark,
                  fontWeight: FontWeight.w800,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 10),
              Text(
                description,
                style: AppTypography.bodyMedium.copyWith(
                  color: AppColors.shayne,
                  height: 1.45,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              AppButton(
                text: 'Delete',
                variant: AppButtonVariant.primaryOrange,
                borderRadius: 18,
                onPressed: () => Navigator.of(sheetContext).pop(true),
              ),
              const SizedBox(height: 12),
              AppButton(
                text: 'Cancel',
                variant: AppButtonVariant.secondary,
                borderRadius: 18,
                onPressed: () => Navigator.of(sheetContext).pop(false),
              ),
            ],
          ),
        ),
      );
    },
  );
  return result == true;
}

/// Shows the Mark as Settled confirmation dialog matching the Ano Tara sheet style.
Future<bool> showMarkAsSettledDialog(
  BuildContext context, {
  required String memberName,
  required String amountLabel,
  required String expenseTitle,
}) async {
  final result = await showModalBottomSheet<bool>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (sheetContext) {
      return Container(
        decoration: const BoxDecoration(
          color: AppColors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          border: Border(
            top: BorderSide(color: AppColors.secondaryDark, width: 2),
            left: BorderSide(color: AppColors.secondaryDark, width: 2),
            right: BorderSide(color: AppColors.secondaryDark, width: 2),
          ),
        ),
        padding: const EdgeInsets.fromLTRB(22, 12, 22, 28),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 44,
                height: 4.5,
                decoration: BoxDecoration(
                  color: AppColors.secondaryDark,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: HardShadowSquareButton(
                  icon: Iconsax.close_circle,
                  backgroundColor: AppColors.white,
                  size: 36,
                  iconSize: 20,
                  onTap: () => Navigator.of(sheetContext).pop(false),
                ),
              ),
              const HexagonAlertBadge(
                color: AppColors.primaryNavy,
                icon: Iconsax.tick_circle,
              ),
              const SizedBox(height: 14),
              Text(
                'Mark as Settled',
                style: AppTypography.h2.copyWith(
                  color: AppColors.secondaryDark,
                  fontWeight: FontWeight.w800,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 10),
              Text(
                'Confirm that $memberName has paid their $amountLabel share for $expenseTitle?',
                style: AppTypography.bodyMedium.copyWith(
                  color: AppColors.shayne,
                  height: 1.45,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              AppButton(
                text: 'Mark as Settled',
                variant: AppButtonVariant.primaryNavy,
                borderRadius: 16,
                onPressed: () => Navigator.of(sheetContext).pop(true),
              ),
              const SizedBox(height: 12),
              AppButton(
                text: 'Cancel',
                variant: AppButtonVariant.secondary,
                borderRadius: 16,
                onPressed: () => Navigator.of(sheetContext).pop(false),
              ),
            ],
          ),
        ),
      );
    },
  );
  return result == true;
}
