import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_typography.dart';
import '../../../../models/subscription_plan.dart';
import 'subscription_widgets.dart';

/// Plan comparison card used on Choose a Plan.
class PlanSelectionCard extends StatelessWidget {
  const PlanSelectionCard({
    super.key,
    required this.plan,
    this.badge,
    this.onChoose,
    this.showButton = true,
    this.buttonText,
    this.unavailable = false,
  });

  final SubscriptionPlan plan;
  final String? badge;
  final VoidCallback? onChoose;
  final bool showButton;
  final String? buttonText;
  final bool unavailable;

  String _count(int? count, String singular, String plural) => count == null
      ? 'Unlimited $plural'
      : '$count ${count == 1 ? singular : plural}';

  @override
  Widget build(BuildContext context) {
    final colors = planColors(plan.id);
    final foreground = colors.foreground;
    final isPlus = plan.id == SubscriptionPlan.plusId;
    final groups = _count(plan.maxGroups, 'group', 'groups');
    final members = _count(plan.maxMembersPerGroup, 'member', 'members');
    final trips = _count(plan.maxActiveTrips, 'active trip', 'active trips');
    final ai = _count(plan.aiGenerations, 'AI itinerary', 'AI itineraries');

    Widget benefit(String text) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 16,
          height: 16,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: foreground.withValues(alpha: plan.isTripPass ? 0.16 : 0.35),
          ),
          child: Icon(Icons.check_rounded, size: 13, color: foreground),
        ),
        const SizedBox(width: 5),
        Expanded(
          child: Text(
            text,
            style: AppTypography.bodySmall.copyWith(
              color: foreground,
              fontWeight: FontWeight.w700,
              height: 1.4,
            ),
          ),
        ),
      ],
    );

    Widget benefitRow(String left, String right) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: benefit(left)),
        const SizedBox(width: 10),
        Expanded(child: benefit(right)),
      ],
    );

    return Opacity(
      opacity: unavailable ? 0.65 : 1,
      child: Container(
        key: ValueKey('plan-selection-${plan.id}'),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: colors.background,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.secondaryDark),
          boxShadow: const [
            BoxShadow(color: AppColors.secondaryDark, offset: Offset(0, 4)),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    plan.name,
                    style: AppTypography.h2.copyWith(
                      color: foreground,
                      fontSize: isPlus ? 30 : 24,
                      fontWeight: FontWeight.w800,
                      height: 1.2,
                    ),
                  ),
                ),
                if (badge != null) ...[
                  const SizedBox(width: 8),
                  Flexible(
                    child: Align(
                      alignment: Alignment.topRight,
                      heightFactor: 1,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: foreground.withValues(alpha: 0.35),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          badge!.toUpperCase(),
                          style: AppTypography.caption.copyWith(
                            color: foreground,
                            fontSize: 9,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 3),
            Text(
              plan.priceLabel,
              style: AppTypography.titleLarge.copyWith(
                color: foreground,
                fontSize: isPlus ? 18 : 16,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 12),
            Divider(height: 1, color: foreground.withValues(alpha: 0.45)),
            const SizedBox(height: 12),
            benefitRow(groups, members),
            const SizedBox(height: 6),
            benefitRow(trips, ai),
            if (plan.isTripPass) ...[
              const SizedBox(height: 6),
              benefit('30 days access'),
            ],
            if (showButton && plan.isPaid) ...[
              const SizedBox(height: 14),
              Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: onChoose == null ? null : const [
                    BoxShadow(
                      color: AppColors.secondaryDark,
                      offset: Offset(0, 3),
                    ),
                  ],
                ),
                child: TextButton(
                  key: ValueKey('plan-card-${plan.id}'),
                  onPressed: unavailable ? null : onChoose,
                  style: TextButton.styleFrom(
                    backgroundColor: isPlus
                        ? AppColors.white
                        : AppColors.primaryNavy,
                    foregroundColor: isPlus
                        ? AppColors.secondaryDark
                        : AppColors.white,
                    disabledBackgroundColor: isPlus
                        ? AppColors.white
                        : AppColors.primaryNavy.withValues(alpha: 0.65),
                    disabledForegroundColor: isPlus
                        ? AppColors.secondaryDark.withValues(alpha: 0.65)
                        : AppColors.white.withValues(alpha: 0.8),
                    minimumSize: const Size.fromHeight(44),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    textStyle: AppTypography.buttonMedium.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: const BorderSide(color: AppColors.secondaryDark),
                    ),
                  ),
                  child: Text(buttonText ?? 'Get ${plan.name}'),
                ),
              ),
              const SizedBox(height: 3),
            ],
          ],
        ),
      ),
    );
  }
}
