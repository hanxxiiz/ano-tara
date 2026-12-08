import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../components/atoms/app_button.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_typography.dart';
import '../../../../models/subscription_plan.dart';
import '../../../../models/subscription_usage.dart';

/// Shared pieces for the subscription and payment screens (Figma 01-05).
/// All cards use the app's "ink outline + hard shadow" look.

const _ink = AppColors.secondaryDark;
const _hardShadow = [BoxShadow(color: _ink, offset: Offset(0, 4))];

BoxDecoration _cardDecoration(Color color, {double radius = 12}) =>
    BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: _ink, width: 2),
      boxShadow: _hardShadow,
    );

/// Small uppercase heading, e.g. "YOUR CURRENT PLAN".
class SubscriptionSectionLabel extends StatelessWidget {
  const SubscriptionSectionLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Text(
      text.toUpperCase(),
      style: AppTypography.badge.copyWith(color: _ink, letterSpacing: 0.4),
    ),
  );
}

/// Big screen heading with a smaller line under it, e.g.
/// "Find your perfect plan" / "Explore your options...".
class SubscriptionHeading extends StatelessWidget {
  const SubscriptionHeading({
    super.key,
    required this.title,
    required this.subtitle,
  });

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(title, style: AppTypography.h4.copyWith(fontWeight: FontWeight.w700)),
      const SizedBox(height: 4),
      Text(subtitle, style: AppTypography.bodySmall.copyWith(color: _ink)),
    ],
  );
}

/// Card colors per plan: Free = navy, Trip Pass = yellow, Plus = orange.
({Color background, Color foreground}) planColors(String planId) =>
    switch (planId) {
      SubscriptionPlan.tripPassId => (
        background: AppColors.semanticYellow,
        foreground: _ink,
      ),
      SubscriptionPlan.plusId => (
        background: AppColors.primaryOrange,
        foreground: AppColors.white,
      ),
      _ => (background: AppColors.primaryNavy, foreground: AppColors.white),
    };

/// Colored plan card: name, price, optional badge ("ACTIVE", "CURRENT PLAN",
/// "RECOMMENDED", "SELECTED") and the "✓" feature lines.
class PlanCard extends StatelessWidget {
  const PlanCard({super.key, required this.plan, this.badge, this.onTap});

  final SubscriptionPlan plan;
  final String? badge;

  /// Null = not tappable.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = planColors(plan.id);
    final fg = colors.foreground;

    final card = Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: _cardDecoration(colors.background, radius: 15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  plan.name,
                  style: AppTypography.h2.copyWith(color: fg),
                ),
              ),
              if (badge != null) _PlanBadge(text: badge!, color: fg),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            plan.priceLabel,
            style: AppTypography.titleLarge.copyWith(color: fg),
          ),
          const SizedBox(height: 12),
          Divider(height: 1, thickness: 1, color: fg.withValues(alpha: 0.5)),
          const SizedBox(height: 10),
          for (final line in plan.featureLines)
            Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: Text(
                line.map((f) => '✓$f').join('  '),
                style: AppTypography.bodySmall.copyWith(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: fg,
                ),
              ),
            ),
        ],
      ),
    );

    if (onTap == null) return card;
    return Semantics(
      button: true,
      label: 'Choose ${plan.name}',
      child: GestureDetector(
        key: ValueKey('plan-card-${plan.id}'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: card,
      ),
    );
  }
}

class _PlanBadge extends StatelessWidget {
  const _PlanBadge({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
    decoration: BoxDecoration(
      color: AppColors.white.withValues(alpha: 0.35),
      borderRadius: BorderRadius.circular(4),
      border: Border.all(color: color.withValues(alpha: 0.6)),
    ),
    child: Text(
      text.toUpperCase(),
      style: AppTypography.caption.copyWith(
        fontSize: 9,
        fontWeight: FontWeight.w700,
        color: color,
      ),
    ),
  );
}

/// One "YOUR USAGE" row: colored icon, title, subtitle and "1 / 1".
class UsageTile extends StatelessWidget {
  const UsageTile({
    super.key,
    required this.icon,
    required this.iconBackground,
    required this.title,
    required this.subtitle,
    required this.quota,
    this.iconColor = AppColors.white,
  });

  final IconData icon;
  final Color iconBackground;
  final Color iconColor;
  final String title;
  final String subtitle;
  final QuotaUsage quota;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(12, 10, 16, 10),
    decoration: _cardDecoration(AppColors.white),
    child: Row(
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: iconBackground,
            borderRadius: BorderRadius.circular(8),
          ),
          alignment: Alignment.center,
          child: Icon(icon, size: 22, color: iconColor),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: AppTypography.titleMedium.copyWith(color: _ink),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: AppTypography.caption.copyWith(color: AppColors.carla),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Text(
          quota.label,
          style: AppTypography.titleMedium.copyWith(
            fontWeight: FontWeight.w700,
            color: _ink,
          ),
        ),
      ],
    ),
  );
}

/// Yellow "ACCESS UNTIL" card shown for paid plans.
class AccessUntilCard extends StatelessWidget {
  const AccessUntilCard({
    super.key,
    required this.planName,
    required this.until,
  });

  final String planName;
  final DateTime until;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
    decoration: _cardDecoration(AppColors.creamYellow),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'ACCESS UNTIL',
                    style: AppTypography.caption.copyWith(
                      fontSize: 9,
                      fontWeight: FontWeight.w700,
                      color: _ink,
                    ),
                  ),
                  Text(
                    formatLongDate(until),
                    style: AppTypography.h3.copyWith(color: _ink),
                  ),
                ],
              ),
            ),
            const Icon(Iconsax.calendar5, size: 26, color: _ink),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          'Your $planName benefits remain active through this date.',
          style: AppTypography.caption.copyWith(color: _ink),
        ),
      ],
    ),
  );
}

/// Orange "Ready for more adventures?" card with the upgrade button.
class UpgradeCard extends StatelessWidget {
  const UpgradeCard({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(16, 16, 12, 16),
    decoration: _cardDecoration(AppColors.primaryOrange, radius: 15),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Ready for more adventures?',
                style: AppTypography.titleLarge.copyWith(
                  color: AppColors.white,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Explore plans with more trips, bigger groups, and extra AI features.',
                style: AppTypography.caption.copyWith(color: AppColors.white),
              ),
              const SizedBox(height: 12),
              AppButton(
                key: const ValueKey('view-upgrade-plans'),
                text: 'View and Upgrade Plans',
                size: AppButtonSize.small,
                customHeight: 36,
                borderRadius: 10,
                isFullWidth: false,
                onPressed: onPressed,
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        const Icon(Iconsax.discover_1, size: 64, color: _ink),
      ],
    ),
  );
}

/// Light-blue note box, e.g. "PAYMENT REMINDER".
class SubscriptionInfoNote extends StatelessWidget {
  const SubscriptionInfoNote({
    super.key,
    required this.title,
    required this.message,
    this.icon = Iconsax.shield_tick5,
  });

  final String title;
  final String message;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: AppColors.primaryNavyLight,
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: AppColors.primaryNavy),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: AppColors.primaryNavy),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title.toUpperCase(),
                style: AppTypography.caption.copyWith(
                  fontWeight: FontWeight.w700,
                  color: AppColors.primaryNavy,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                message,
                style: AppTypography.caption.copyWith(color: _ink),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// White box with the "Plus · 1 month / Transaction fee / TOTAL DUE" rows.
class PaymentSummaryCard extends StatelessWidget {
  const PaymentSummaryCard({super.key, required this.plan});

  final SubscriptionPlan plan;

  @override
  Widget build(BuildContext context) {
    Widget row(String label, String value, {bool total = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: total
                  ? AppTypography.titleMedium.copyWith(
                      fontWeight: FontWeight.w800,
                      color: _ink,
                    )
                  : AppTypography.bodySmall.copyWith(color: _ink),
            ),
          ),
          Text(
            value,
            style: total
                ? AppTypography.h3.copyWith(color: _ink)
                : AppTypography.bodySmall.copyWith(
                    fontWeight: FontWeight.w600,
                    color: _ink,
                  ),
          ),
        ],
      ),
    );
    const divider = Divider(height: 1, thickness: 1, color: AppColors.borderLight);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      decoration: _cardDecoration(AppColors.white),
      child: Column(
        children: [
          row('${plan.name} · ${plan.durationLabel}', plan.priceText),
          divider,
          row('Transaction fee', 'Free'),
          divider,
          row('TOTAL DUE', plan.priceText, total: true),
        ],
      ),
    );
  }
}

const _months = [
  'January', 'February', 'March', 'April', 'May', 'June', 'July',
  'August', 'September', 'October', 'November', 'December',
];

/// "January 1, 2027"
String formatLongDate(DateTime d) => '${_months[d.month - 1]} ${d.day}, ${d.year}';
