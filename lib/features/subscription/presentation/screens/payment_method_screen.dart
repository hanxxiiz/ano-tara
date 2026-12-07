import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../components/atoms/app_button.dart';
import '../../../../components/organisms/app_top_bar.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_typography.dart';
import '../../../../models/subscription_plan.dart';
import '../widgets/subscription_widgets.dart';
import 'payment_success_screen.dart';

/// Figma 04 - Payment Method (QR Ph).
///
/// PLACEHOLDER until task 1 (Payment Integration): the QR below is an icon,
/// not a real payment code. Task 1 will create the payment in an Edge
/// Function, show its real QR here, and check the payment status.
class PaymentMethodScreen extends StatelessWidget {
  const PaymentMethodScreen({super.key, required this.plan});

  final SubscriptionPlan plan;

  @override
  Widget build(BuildContext context) {
    Widget step(String text) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text(
        text,
        style: AppTypography.bodySmall.copyWith(color: AppColors.secondaryDark),
      ),
    );

    return Scaffold(
      backgroundColor: AppColors.white,
      appBar: const AppTopBar(title: 'Payment Method'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 32),
        children: [
          const SubscriptionHeading(
            title: 'One last step',
            subtitle: 'Complete your payment securely using QR PH.',
          ),
          const SizedBox(height: 22),
          Center(
            child: Semantics(
              label: 'QR Ph payment code for ${plan.name} (placeholder)',
              child: Container(
                key: const ValueKey('qr-placeholder'),
                width: 190,
                height: 190,
                decoration: BoxDecoration(
                  color: AppColors.semanticYellow,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.secondaryDark, width: 2),
                  boxShadow: const [
                    BoxShadow(color: AppColors.secondaryDark, offset: Offset(0, 4)),
                  ],
                ),
                alignment: Alignment.center,
                child: const Icon(
                  Icons.qr_code_2,
                  size: 160,
                  color: AppColors.secondaryDark,
                ),
              ),
            ),
          ),
          const SizedBox(height: 26),
          step('1. Open GCash, Maya or your bank app'),
          step('2. Tap Scan QR and scan this code'),
          step('3. Return here to check payment status'),
          const SizedBox(height: 10),
          const SubscriptionInfoNote(
            icon: Iconsax.shield_tick5,
            title: 'Payment details stay secure',
            message:
                'This is a QR checkout. You will never need to share your account password with the person receiving payment.',
          ),
          // Developer-only shortcut so the flow can be tested before real
          // payments exist (task 1). Never shown in a release build, and it
          // does NOT change the plan in the database.
          if (kDebugMode) ...[
            const SizedBox(height: 24),
            AppButton(
              key: const ValueKey('simulate-payment'),
              text: 'Simulate successful payment (dev only)',
              variant: AppButtonVariant.ghost,
              size: AppButtonSize.small,
              onPressed: () => Navigator.of(context).pushReplacement(
                MaterialPageRoute<void>(
                  builder: (_) => PaymentSuccessScreen(plan: plan),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
