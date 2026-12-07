import 'package:flutter/material.dart';

import '../../../../components/atoms/app_button.dart';
import '../../../../components/organisms/app_top_bar.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../models/subscription_plan.dart';
import '../../../../services/payment_service.dart';
import '../widgets/subscription_widgets.dart';
import 'payment_method_screen.dart';

/// Figma 03 - Review Payment: selected plan, payment summary, Continue.
class ReviewPaymentScreen extends StatelessWidget {
  const ReviewPaymentScreen({super.key, required this.plan, this.payments});

  final SubscriptionPlan plan;
  final PaymentService? payments;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.white,
      appBar: const AppTopBar(title: 'Review Payment'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
        children: [
          const SubscriptionHeading(
            title: 'Almost there',
            subtitle: 'Check your plan before paying.',
          ),
          const SizedBox(height: 16),
          PlanCard(plan: plan, badge: 'Selected'),
          const SizedBox(height: 22),
          const SubscriptionSectionLabel('Payment summary'),
          PaymentSummaryCard(plan: plan),
          const SizedBox(height: 18),
          const SubscriptionInfoNote(
            title: 'Payment reminder',
            message:
                'Please review your selected plan and payment details carefully before proceeding.',
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: AppButton(
          key: const ValueKey('review-continue'),
          text: 'Continue',
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => PaymentMethodScreen(plan: plan, service: payments),
            ),
          ),
        ),
      ),
    );
  }
}
