import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../app_routes.dart';
import '../../../../components/atoms/app_button.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_typography.dart';
import '../../../../models/subscription_plan.dart';

/// Figma 05 - Payment Successful.
///
/// Back is disabled so the user can't return to the QR screen; they leave
/// with "Start Exploring" (Home) or "View Subscription".
class PaymentSuccessScreen extends StatelessWidget {
  const PaymentSuccessScreen({super.key, required this.plan});

  final SubscriptionPlan plan;

  void _viewSubscription(BuildContext context) {
    Navigator.of(context).popUntil(
      (route) => route.settings.name == AppRoutes.subscription || route.isFirst,
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: AppColors.white,
        body: SafeArea(
          minimum: const EdgeInsets.fromLTRB(24, 16, 24, 24),
          child: Column(
            children: [
              const Spacer(),
              const Icon(
                Iconsax.verify5,
                size: 120,
                color: AppColors.primaryOrange,
              ),
              const SizedBox(height: 18),
              Text(
                'Payment Successful!',
                textAlign: TextAlign.center,
                style: AppTypography.h4.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              Text(
                'Your ${plan.priceText} payment is confirmed. '
                'Your ${plan.name} plan is now active.',
                textAlign: TextAlign.center,
                style: AppTypography.bodySmall.copyWith(
                  color: AppColors.secondaryDark,
                ),
              ),
              const Spacer(),
              AppButton(
                key: const ValueKey('start-exploring'),
                text: 'Start Exploring',
                onPressed: () => Navigator.of(
                  context,
                ).pushNamedAndRemoveUntil(AppRoutes.home, (_) => false),
              ),
              const SizedBox(height: 14),
              AppButton(
                key: const ValueKey('view-subscription'),
                text: 'View Subscription',
                variant: AppButtonVariant.secondary,
                onPressed: () => _viewSubscription(context),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
