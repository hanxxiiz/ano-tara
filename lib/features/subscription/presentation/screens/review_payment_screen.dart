import 'package:flutter/material.dart';

import '../../../../components/atoms/app_button.dart';
import '../../../../components/organisms/app_top_bar.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/theme/slide_page_route.dart';
import '../../../../models/subscription_plan.dart';
import '../../../../services/payment_service.dart';
import '../widgets/subscription_widgets.dart';
import '../widgets/plan_selection_card.dart';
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
          PlanSelectionCard(plan: plan, badge: 'Selected', showButton: false),
          const SizedBox(height: 22),
          const SubscriptionSectionLabel('Payment summary'),
          PaymentSummaryCard(plan: plan),
          const SizedBox(height: 18),
          const SubscriptionInfoNote(
            title: 'Payment reminder',
            message:
                'Choose your payment method on Xendit. Your plan activates after your payment is confirmed.',
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: AppButton(
          key: const ValueKey('review-continue'),
          text: 'Continue to payment',
          borderRadius: 12,
          onPressed: () => Navigator.of(context).push(
            SlidePageRoute<void>(
              slideRight: true,
              page: PaymentMethodScreen(plan: plan, service: payments),
            ),
          ),
        ),
      ),
    );
  }
}
