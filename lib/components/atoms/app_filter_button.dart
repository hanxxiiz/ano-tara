import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';

import '../../core/constants/app_colors.dart';
import 'app_tap_bounce.dart';

/// The one icon every "Filter" button in the app uses.
const IconData kFilterIcon = Iconsax.filter5;

/// Standard "Filter" pill. Tapping it should open a filter modal.
/// Shows a small orange dot when filters other than the defaults are on.
class AppFilterButton extends StatelessWidget {
  const AppFilterButton({
    super.key,
    required this.onTap,
    this.label = 'Filter',
    this.hasActiveFilters = false,
    this.semanticLabel,
  });

  final VoidCallback onTap;
  final String label;
  final bool hasActiveFilters;

  /// Screen reader label. Defaults to [label].
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      widthFactor: 1,
      child: SizedBox(
        height: 36,
        child: AppTapBounce(
          onTap: onTap,
          semanticLabel: semanticLabel ?? label,
          builder: (context, pressed) => Container(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: const Color(0xFFE9E7E7),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.secondaryDark, width: 1.5),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  kFilterIcon,
                  size: 16,
                  color: AppColors.secondaryDark,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'Urbanist',
                      color: AppColors.secondaryDark,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (hasActiveFilters) ...[
                  const SizedBox(width: 6),
                  Container(
                    width: 7,
                    height: 7,
                    decoration: const BoxDecoration(
                      color: AppColors.primaryOrange,
                      shape: BoxShape.circle,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
