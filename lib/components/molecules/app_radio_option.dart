import 'package:flutter/material.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/app_typography.dart';

/// Radio option row matching Figma "05.14 Filter Trips":
/// Selected rows sit on a highlighted yellow card; unselected rows show the ring only.
class AppRadioOption extends StatelessWidget {
  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  const AppRadioOption({
    super.key,
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: isSelected,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          constraints: const BoxConstraints(minHeight: 36),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          // Fade to the same colors at alpha 0, not Colors.transparent
          // (transparent black): lerping yellow toward black flashed a dark
          // trail on the row being deselected.
          decoration: BoxDecoration(
            color: isSelected
                ? AppColors.highlightYellow
                : AppColors.highlightYellow.withValues(alpha: 0),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: isSelected
                  ? AppColors.secondaryDark
                  : AppColors.secondaryDark.withValues(alpha: 0),
              width: 1.6,
            ),
            boxShadow: [
              BoxShadow(
                color: isSelected
                    ? AppColors.secondaryDark
                    : AppColors.secondaryDark.withValues(alpha: 0),
                offset: const Offset(0, 2),
                blurRadius: 0,
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  color: AppColors.white,
                  shape: BoxShape.circle,
                  border: Border.all(color: AppColors.secondaryDark, width: 1.4),
                ),
                alignment: Alignment.center,
                child: isSelected
                    ? Container(
                        width: 9,
                        height: 9,
                        decoration: const BoxDecoration(
                          color: AppColors.secondaryDark,
                          shape: BoxShape.circle,
                        ),
                      )
                    : null,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  style: AppTypography.titleMedium.copyWith(
                    color: AppColors.secondaryDark,
                    fontSize: 14,
                    fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
