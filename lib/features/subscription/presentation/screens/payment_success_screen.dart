import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../app_routes.dart';
import '../../../../components/atoms/app_button.dart';
import '../../../../components/atoms/app_icon.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_typography.dart';
import '../../../../models/subscription_plan.dart';

/// Figma 05 - Payment Successful.
///
/// Back is disabled so the user can't return to the checkout screen; they leave
/// with "Start Exploring" (Home) or "View Subscription".
class PaymentSuccessScreen extends StatelessWidget {
  const PaymentSuccessScreen({super.key, required this.plan});

  final SubscriptionPlan plan;

  void _viewSubscription(BuildContext context) {
    final navigator = Navigator.of(context);
    var restored = false;
    navigator.popUntil((route) {
      restored = route.settings.name == AppRoutes.subscription;
      return restored || route.isFirst;
    });
    // A cold checkout return may have no subscription screen in its stack.
    if (!restored) navigator.pushNamed(AppRoutes.subscription);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: Align(
                  alignment: const Alignment(0, 0.25),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Column(
                      children: [
                        const AppIcon(
                          Iconsax.verify5,
                          size: 136,
                          color: AppColors.primaryOrange,
                        ),
                        const SizedBox(height: 28),
                        Text(
                          'Payment Successful!',
                          textAlign: TextAlign.center,
                          style: AppTypography.h4.copyWith(
                            color: AppColors.secondaryDark,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'Your ${plan.name} plan is now active. Get ready for more adventures!',
                          textAlign: TextAlign.center,
                          style: AppTypography.bodyMedium.copyWith(
                            color: AppColors.secondaryDark,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  8,
                  0,
                  8,
                  (MediaQuery.sizeOf(context).height * 0.14).clamp(32, 120),
                ),
                child: Column(
                  children: [
                    AppButton(
                      key: const ValueKey('start-exploring'),
                      text: 'Start Exploring',
                      customHeight: 50,
                      borderRadius: 16,
                      onPressed: () => Navigator.of(
                        context,
                      ).pushNamedAndRemoveUntil(AppRoutes.home, (_) => false),
                    ),
                    const SizedBox(height: 14),
                    AppButton(
                      key: const ValueKey('view-subscription'),
                      text: 'View Subscription',
                      variant: AppButtonVariant.secondary,
                      customHeight: 50,
                      borderRadius: 16,
                      onPressed: () => _viewSubscription(context),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
