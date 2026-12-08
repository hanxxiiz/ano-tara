import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../components/atoms/app_button.dart';
import '../../../../components/atoms/app_icon.dart';
import '../../../../components/atoms/iconsax_solid_paths.dart';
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
      text,
      style: AppTypography.titleMedium.copyWith(color: _ink, fontWeight: FontWeight.w800),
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
    this.foregroundColor,
    this.secondaryColor,
  });

  final String title;
  final String subtitle;
  final Color? foregroundColor;
  final Color? secondaryColor;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        style: AppTypography.h4.copyWith(
          fontWeight: FontWeight.w700,
          color: foregroundColor,
        ),
      ),
      const SizedBox(height: 4),
      Text(
        subtitle,
        style: AppTypography.bodySmall.copyWith(color: secondaryColor ?? _ink),
      ),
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
          child: Center(
            child: icon == Iconsax.routing5
                ? SizedBox(width: 22, height: 22, child: CustomPaint(painter: _CenteredTripIcon(iconColor)))
                : AppIcon(icon, size: 22, color: iconColor),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Flexible(child: Text(title, style: AppTypography.titleMedium.copyWith(color: _ink, fontWeight: FontWeight.w800))),
                if (quota.isAtLimit) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(color: const Color(0xFFFFD2C8), border: Border.all(color: _ink), borderRadius: BorderRadius.circular(5)),
                    child: Text('FULL', style: AppTypography.caption.copyWith(color: _ink, fontSize: 9, fontWeight: FontWeight.w800)),
                  ),
                ],
              ]),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: AppTypography.caption.copyWith(color: AppColors.carla),
              ),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: quota.fraction,
                  minHeight: 5,
                  backgroundColor: const Color(0xFFDDE1EA),
                  valueColor: AlwaysStoppedAnimation<Color>(quota.isAtLimit ? AppColors.primaryOrange : AppColors.primaryNavy),
                ),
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

class _CenteredTripIcon extends CustomPainter {
  const _CenteredTripIcon(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final path = buildIconsaxSolidPath(Iconsax.routing5.codePoint, size);
    if (path == null) return;
    final bounds = path.getBounds();
    canvas.translate(size.width / 2 - bounds.center.dx, size.height / 2 - bounds.center.dy);
    canvas.drawPath(path, Paint()..color = color..style = PaintingStyle.fill..isAntiAlias = true);
  }

  @override
  bool shouldRepaint(covariant _CenteredTripIcon oldDelegate) => oldDelegate.color != color;
}

/// Expiration date and remaining time for a paid plan.
class AccessUntilCard extends StatelessWidget {
  const AccessUntilCard({super.key, required this.planName, required this.until, this.start});

  final String planName;
  final DateTime until;
  final DateTime? start;

  @override
  Widget build(BuildContext context) {
    final end = until.toLocal();
    final remaining = end.difference(DateTime.now());
    final days = remaining.isNegative ? 0 : (remaining.inSeconds / 86400).ceil();
    final total = start == null ? 0 : until.difference(start!).inSeconds;
    // Older subscriptions may not have a start date; estimate a 30-day term.
    final termSeconds = total > 0 ? total : const Duration(days: 30).inSeconds;
    final progress = (remaining.inSeconds / termSeconds).clamp(0.0, 1.0);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _cardDecoration(AppColors.white, radius: 15),
      child: Row(children: [
        Stack(
          clipBehavior: Clip.none,
          children: [
        Container(
          width: 86,
          decoration: BoxDecoration(
            color: AppColors.white,
            border: Border.all(color: _ink),
            borderRadius: BorderRadius.circular(12),
            boxShadow: const [BoxShadow(color: _ink, offset: Offset(0, 4))],
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 5),
              color: AppColors.primaryOrange,
              child: Text(_months[end.month - 1].substring(0, 3).toUpperCase(), textAlign: TextAlign.center,
                style: AppTypography.caption.copyWith(color: AppColors.white, fontWeight: FontWeight.w800)),
            ),
            Text('${end.day}', style: AppTypography.h1.copyWith(fontSize: 40, color: _ink, fontWeight: FontWeight.w900)),
            Padding(padding: const EdgeInsets.only(bottom: 8), child: Text('${end.year}',
              style: AppTypography.caption.copyWith(color: _ink, fontWeight: FontWeight.w700))),
          ]),
        ),
        for (final left in [20.0, 60.0])
          Positioned(
            top: -6,
            left: left,
            child: Container(
              width: 7,
              height: 18,
              decoration: BoxDecoration(color: _ink, borderRadius: BorderRadius.circular(4)),
            ),
          ),
          ],
        ),
        const SizedBox(width: 18),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('$planName access'.toUpperCase(), style: AppTypography.caption.copyWith(color: _ink, fontWeight: FontWeight.w800, letterSpacing: 0.8)),
          const SizedBox(height: 4),
          Wrap(crossAxisAlignment: WrapCrossAlignment.end, spacing: 6, children: [
            Text('$days', style: AppTypography.h1.copyWith(fontSize: 40, height: 1, color: _ink, fontWeight: FontWeight.w900)),
            Padding(padding: const EdgeInsets.only(bottom: 3), child: Text(days == 1 ? 'day left' : 'days left', style: AppTypography.titleMedium.copyWith(color: _ink, fontWeight: FontWeight.w800))),
          ]),
          const SizedBox(height: 12),
          Container(
            decoration: BoxDecoration(border: Border.all(color: _ink), borderRadius: BorderRadius.circular(8)),
            child: ClipRRect(borderRadius: BorderRadius.circular(8), child: LinearProgressIndicator(
              value: progress, minHeight: 8, backgroundColor: AppColors.borderLight,
              valueColor: const AlwaysStoppedAnimation<Color>(AppColors.semanticYellow),
            )),
          ),
        ])),
      ]),
    );
  }
}

/// Orange "Ready for more adventures?" card with the upgrade button.
class UpgradeCard extends StatelessWidget {
  const UpgradeCard({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    Widget illustrationCard(Color color, double angle, double left, double top) =>
        Positioned(
          left: left,
          top: top,
          child: Transform.rotate(
            angle: angle,
            child: Container(
              width: 64,
              height: 84,
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(11),
                border: Border.all(color: _ink, width: 1.5),
                boxShadow: const [BoxShadow(color: _ink, offset: Offset(0, 3))],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var i = 0; i < 3; i++) ...[
                    Container(
                      width: i == 0 ? 29 : 42,
                      height: 5,
                      decoration: BoxDecoration(
                        color: AppColors.white.withValues(alpha: i == 0 ? 1 : 0.55),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    const SizedBox(height: 7),
                  ],
                ],
              ),
            ),
          ),
        );

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _cardDecoration(AppColors.white, radius: 15),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Explore our plans', style: AppTypography.h3.copyWith(color: _ink, fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                Text('Find the plan that fits your trips.', style: AppTypography.bodySmall.copyWith(color: _ink)),
                const SizedBox(height: 12),
                AppButton(
                  key: const ValueKey('view-upgrade-plans'),
                  text: 'View plans',
                  size: AppButtonSize.small,
                  customHeight: 36,
                  borderRadius: 16,
                  isFullWidth: false,
                  onPressed: onPressed,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 124,
            height: 108,
            child: Stack(children: [
              illustrationCard(AppColors.primaryNavy, -0.27, 6, 15),
              illustrationCard(AppColors.semanticYellow, -0.06, 30, 3),
              illustrationCard(AppColors.primaryOrange, 0.18, 54, 11),
            ]),
          ),
        ],
      ),
    );
  }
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
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: AppTypography.caption.copyWith(
            color: AppColors.primaryNavy,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 3),
        Text(message, style: AppTypography.bodySmall.copyWith(color: _ink)),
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
    const divider = Divider(
      height: 1,
      thickness: 1,
      color: AppColors.borderLight,
    );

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
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

/// "January 1, 2027"
String formatLongDate(DateTime d) =>
    '${_months[d.month - 1]} ${d.day}, ${d.year}';
