import 'dart:async';
import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../components/organisms/app_top_bar.dart';
import '../../../../core/theme/slide_page_route.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_typography.dart';
import '../../../../models/subscription_plan.dart';
import '../../../../models/subscription_usage.dart';
import '../../../../services/payment_service.dart';
import '../../../../services/subscription_service.dart';
import '../../../subscription/presentation/screens/choose_plan_screen.dart';
import '../../../subscription/presentation/widgets/subscription_widgets.dart';
import '../../../subscription/presentation/widgets/plan_selection_card.dart';

/// Figma 01 - Manage Subscription.
///
/// Shows the current plan, its expiry date (paid plans), how much of each
/// limit is used ("1 / 1"), and, for organizers only, the upgrade card.
/// The limits themselves are enforced by the database.
class SubscriptionScreen extends StatefulWidget {
  const SubscriptionScreen({super.key, this.service, this.payments});

  final SubscriptionService? service;
  final PaymentService? payments;

  @override
  State<SubscriptionScreen> createState() => _SubscriptionScreenState();
}

class _SubscriptionData {
  const _SubscriptionData(this.usage, this.plans);

  final SubscriptionUsage usage;
  final List<SubscriptionPlan> plans;
}

class _SubscriptionScreenState extends State<SubscriptionScreen>
    with WidgetsBindingObserver {
  Timer? _expiryTimer;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _expiryTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  late final SubscriptionService _service =
      widget.service ?? SubscriptionService();
  late Future<_SubscriptionData?> _data = _load();

  Future<_SubscriptionData?> _load() async {
    try {
      final usage = await _service.fetchUsage();
      _expiryTimer?.cancel();
      if (mounted && usage.periodEnd?.isAfter(DateTime.now()) == true) {
        final remaining = usage.periodEnd!.difference(DateTime.now());
        _expiryTimer = Timer(
          remaining > const Duration(days: 1)
              ? const Duration(days: 1)
              : remaining + const Duration(milliseconds: 20),
          () {
            if (mounted) _refresh();
          },
        );
      }
      List<SubscriptionPlan> plans;
      try {
        plans = await _service.fetchPlans();
        if (plans.isEmpty) plans = SubscriptionPlan.fallbackCatalog;
      } catch (e) {
        debugPrint('Plan list unavailable, using built-in catalog: $e');
        plans = SubscriptionPlan.fallbackCatalog;
      }
      return _SubscriptionData(usage, plans);
    } catch (e) {
      debugPrint('Subscription usage unavailable: $e');
      return null;
    }
  }

  Future<void> _refresh() async {
    final next = _load();
    setState(() {
      _data = next;
    });
    await next;
  }

  Future<void> _openPlans(_SubscriptionData data) async {
    await Navigator.of(context).push(
      SlidePageRoute<void>(
        slideRight: true,
        page: ChoosePlanScreen(
          plans: data.plans,
          currentPlanId: data.usage.planId,
          usage: data.usage,
          subscriptions: _service,
          payments: widget.payments,
        ),
      ),
    );
    // The plan may have changed after a payment.
    if (mounted) await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.white,
      appBar: const AppTopBar(title: 'Manage Subscription'),
      body: FutureBuilder<_SubscriptionData?>(
        future: _data,
        builder: (context, snapshot) {
          final loading = snapshot.connectionState != ConnectionState.done;
          final data = snapshot.data;
          if (loading) {
            return const Center(child: CircularProgressIndicator());
          }
          return RefreshIndicator(
            onRefresh: _refresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 32),
              children: [
                if (data == null)
                  Padding(
                    padding: const EdgeInsets.only(top: 80),
                    child: Text(
                      'Usage is unavailable right now. Pull down to try again.',
                      textAlign: TextAlign.center,
                      style: AppTypography.bodyMedium,
                    ),
                  )
                else
                  ..._content(data),
              ],
            ),
          );
        },
      ),
    );
  }

  List<Widget> _content(_SubscriptionData data) {
    final usage = data.usage;
    final plan = SubscriptionPlan.find(data.plans, usage.planId);
    final aiSubtitle = plan.isTripPass
        ? 'AI-generated itineraries this pass'
        : 'AI-generated itineraries this month';

    return [
      const SubscriptionSectionLabel('Your Current Plan'),
      PlanSelectionCard(plan: plan, badge: 'Active', showButton: false),
      if (plan.isPaid && usage.periodEnd != null) ...[
        const SizedBox(height: 22),
        const SubscriptionSectionLabel('Plan Expiration'),
        AccessUntilCard(planName: plan.name, until: usage.periodEnd!, start: usage.periodStart),
      ],
      const SizedBox(height: 22),
      const SubscriptionSectionLabel('Your Usage'),
      Container(
        decoration: BoxDecoration(
          color: AppColors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.secondaryDark),
          boxShadow: const [BoxShadow(color: AppColors.secondaryDark, offset: Offset(0, 4))],
        ),
        child: Column(children: [
      UsageTile(
        key: const ValueKey('usage-groups'),
        icon: Iconsax.people5,
        iconBackground: AppColors.primaryOrange,
        title: 'Active groups',
        subtitle: "Groups you've created",
        quota: usage.groups,
      ),
      const Divider(height: 1, indent: 12, endIndent: 12),
      UsageTile(
        key: const ValueKey('usage-trips'),
        icon: Iconsax.routing5,
        iconBackground: AppColors.semanticYellow,
        title: 'Active Trips',
        subtitle: "Trips you're currently planning",
        quota: usage.activeTrips,
      ),
      const Divider(height: 1, indent: 12, endIndent: 12),
      UsageTile(
        key: const ValueKey('usage-ai'),
        icon: Iconsax.magicpen5,
        iconBackground: AppColors.primaryNavy,
        title: 'AI Itineraries',
        subtitle: aiSubtitle,
        quota: usage.aiGenerations,
      ),
        ]),
      ),
      // Members (users who organize no group) never see billing.
      if (usage.canManageBilling) ...[
        const SizedBox(height: 24),
        UpgradeCard(onPressed: () => _openPlans(data)),
      ],
    ];
  }
}
