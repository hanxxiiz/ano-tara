import 'package:flutter/material.dart';

import '../../../../components/organisms/app_top_bar.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../models/subscription_plan.dart';
import '../../../../services/payment_service.dart';
import '../widgets/subscription_widgets.dart';
import 'review_payment_screen.dart';

/// Figma 02 - Choose a Plan (Free, Trip Pass, Plus).
///
/// Paid plans other than the current one can be tapped to continue to
/// Review Payment. Only organizers reach this screen (see Manage Subscription).
class ChoosePlanScreen extends StatelessWidget {
  const ChoosePlanScreen({
    super.key,
    required this.plans,
    required this.currentPlanId,
    this.payments,
  });

  final List<SubscriptionPlan> plans;
  final String currentPlanId;
  final PaymentService? payments;

  String? _badgeFor(SubscriptionPlan plan) {
    if (plan.id == currentPlanId) return 'Current plan';
    if (plan.id == SubscriptionPlan.plusId) return 'Recommended';
    return null;
  }

  /// Same rule as the database: no buying the current plan again, and no
  /// Trip Pass while Plus is active (that would be a downgrade).
  bool _canBuy(SubscriptionPlan plan) =>
      plan.isPaid &&
      plan.id != currentPlanId &&
      !(currentPlanId == SubscriptionPlan.plusId && plan.isTripPass);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.white,
      appBar: const AppTopBar(title: 'Choose a Plan'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 32),
        children: [
          const SubscriptionHeading(
            title: 'Find your perfect plan',
            subtitle:
                'Explore your options and choose what works best for your trips.',
          ),
          const SizedBox(height: 18),
          for (final plan in SubscriptionPlan.sorted(plans)) ...[
            PlanCard(
              plan: plan,
              badge: _badgeFor(plan),
              onTap: _canBuy(plan)
                  ? () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => ReviewPaymentScreen(plan: plan, payments: payments),
                      ),
                    )
                  : null,
            ),
            const SizedBox(height: 18),
          ],
        ],
      ),
    );
  }
}
