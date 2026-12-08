import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_typography.dart';
import '../../../../models/subscription_plan.dart';
import 'subscription_widgets.dart';

const _ink = AppColors.secondaryDark;

BoxDecoration _checkoutCard() => BoxDecoration(
  color: AppColors.white,
  borderRadius: BorderRadius.circular(16),
  border: Border.all(color: _ink),
  boxShadow: const [BoxShadow(color: _ink, offset: Offset(0, 4))],
);

/// The price shown after reservation comes from the authenticated backend.
class SecureCheckoutSummary extends StatelessWidget {
  const SecureCheckoutSummary({
    super.key,
    required this.plan,
    required this.amount,
  });

  final SubscriptionPlan plan;
  final num amount;

  @override
  Widget build(BuildContext context) {
    final colors = planColors(plan.id);
    Widget line(String label, String value) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: AppTypography.bodySmall.copyWith(color: AppColors.slate),
            ),
          ),
          Text(
            value,
            style: AppTypography.titleMedium.copyWith(
              fontSize: 13,
              color: _ink,
            ),
          ),
        ],
      ),
    );
    return Container(
      key: const ValueKey('checkout-summary'),
      decoration: _checkoutCard(),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              color: colors.background,
              padding: const EdgeInsets.fromLTRB(16, 9, 16, 9),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    plan.name,
                    style: AppTypography.h2.copyWith(
                      color: colors.foreground,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    '${plan.durationLabel} plan',
                    style: AppTypography.bodySmall.copyWith(
                      color: colors.foreground,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, thickness: 1, color: _ink),
            line('Subtotal', formatPeso(amount)),
            const Divider(
              height: 1,
              thickness: 1,
              indent: 16,
              endIndent: 16,
              color: AppColors.borderLight,
            ),
            line('Transaction fee', 'Free'),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: SizedBox(height: 1, width: double.infinity, child: CustomPaint(painter: _DashedDivider())),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 11, 16, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Total due',
                      style: AppTypography.titleLarge.copyWith(
                        color: _ink,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Text(
                    formatPeso(amount),
                    style: AppTypography.h1.copyWith(
                      color: _ink,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Informational groups; the payment method is selected at checkout.
class SecureCheckoutMethods extends StatelessWidget {
  const SecureCheckoutMethods({super.key, this.isTest = false});
  final bool isTest;

  @override
  Widget build(BuildContext context) {
    Widget card(String title, String description, IconData icon, Color color) =>
        Container(
          padding: const EdgeInsets.all(12),
          decoration: _checkoutCard(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: _ink),
                ),
                child: Icon(icon, color: color == AppColors.semanticYellow ? _ink : AppColors.white, size: 20),
              ),
              const SizedBox(height: 6),
              Text(title, style: AppTypography.titleMedium.copyWith(color: _ink, fontWeight: FontWeight.w800)),
              Text(description, style: AppTypography.caption.copyWith(color: AppColors.slate)),
            ],
          ),
        );

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Ways to pay', style: AppTypography.titleMedium.copyWith(color: _ink, fontWeight: FontWeight.w800)),
      const SizedBox(height: 12),
      IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(child: card('Cards', 'Credit or debit', Icons.credit_card_rounded, AppColors.primaryNavy)),
          const SizedBox(width: 10),
          Expanded(child: card('E-wallets', 'GCash, Maya, and more', Icons.account_balance_wallet_outlined, AppColors.primaryOrange)),
        ]),
      ),
      const SizedBox(height: 12),
      IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(child: card('Online banking', 'Pay from your bank', Icons.account_balance_rounded, AppColors.semanticYellow)),
          const SizedBox(width: 10),
          Expanded(child: card('QR Ph', 'Scan with any app', Icons.qr_code_rounded, AppColors.shayne)),
        ]),
      ),
      const SizedBox(height: 14),
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.primaryNavyLight,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.gpp_maybe, color: AppColors.primaryNavy, size: 20),
            const SizedBox(width: 8),
            Expanded(child: Text('PAYMENT REMINDER', style: AppTypography.titleMedium.copyWith(
              color: AppColors.primaryNavy, fontWeight: FontWeight.w800))),
          ]),
          const SizedBox(height: 4),
          Text("You'll choose how to pay on the next page. Your plan activates once payment is confirmed.",
            style: AppTypography.bodySmall.copyWith(color: _ink)),
        ]),
      ),
    ]);
  }
}

class _DashedDivider extends CustomPainter {
  const _DashedDivider();
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = AppColors.ann
      ..strokeWidth = 1;
    for (double x = 0; x < size.width; x += 10) {
      canvas.drawLine(
        Offset(x, 0.5),
        Offset((x + 6).clamp(0, size.width), 0.5),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _DashedDivider oldDelegate) => false;
}
