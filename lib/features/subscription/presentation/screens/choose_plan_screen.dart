import 'dart:async';
import 'package:flutter/material.dart';
import '../../../../components/organisms/app_top_bar.dart';
import '../../../../core/theme/slide_page_route.dart';
import '../../../../models/subscription_plan.dart';
import '../../../../models/subscription_usage.dart';
import '../../../../services/payment_service.dart';
import '../../../../services/subscription_service.dart';
import '../widgets/plan_selection_card.dart';
import '../widgets/subscription_widgets.dart';
import 'payment_method_screen.dart';

class ChoosePlanScreen extends StatefulWidget {
  const ChoosePlanScreen({
    super.key,
    required this.plans,
    required this.currentPlanId,
    this.usage,
    this.subscriptions,
    this.payments,
    this.now,
  });
  final List<SubscriptionPlan> plans;
  final String currentPlanId;
  final SubscriptionUsage? usage;
  final SubscriptionService? subscriptions;
  final PaymentService? payments;
  final DateTime Function()? now;
  @override
  State<ChoosePlanScreen> createState() => _ChoosePlanScreenState();
}

class _ChoosePlanScreenState extends State<ChoosePlanScreen>
    with WidgetsBindingObserver {
  SubscriptionUsage? _usage;
  Timer? _expiryTimer, _refreshTimer;
  bool _choosing = false;
  Future<bool>? _refreshFuture;
  DateTime get _now => widget.now?.call() ?? DateTime.now();
  String get _current => _usage?.effectivePlanId(_now) ?? widget.currentPlanId;
  String? get _renewal => _usage?.renewalPlanId(_now);
  @override
  void initState() {
    super.initState();
    _usage = widget.usage;
    WidgetsBinding.instance.addObserver(this);
    _scheduleExpiry();
    if (widget.subscriptions != null) {
      _refreshTimer = Timer.periodic(
        const Duration(seconds: 30),
        (_) => _refresh(),
      );
    }
  }

  void _scheduleExpiry() {
    _expiryTimer?.cancel();
    final end = _usage?.periodEnd;
    if (end != null && end.isAfter(_now)) {
      final remaining = end.difference(_now);
      _expiryTimer = Timer(
        remaining > const Duration(days: 1)
            ? const Duration(days: 1)
            : remaining + const Duration(milliseconds: 20),
        () {
          if (!mounted) return;
          setState(() {});
          _scheduleExpiry();
          _refresh();
        },
      );
    }
  }

  Future<bool> _refresh() {
    if (widget.subscriptions == null) return Future.value(true);
    return _refreshFuture ??= _readUsage().whenComplete(
      () => _refreshFuture = null,
    );
  }

  Future<bool> _readUsage() async {
    try {
      final usage = await widget.subscriptions!.fetchUsage();
      if (!mounted) return false;
      setState(() => _usage = usage);
      _scheduleExpiry();
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _expiryTimer?.cancel();
    _refreshTimer?.cancel();
    super.dispose();
  }

  bool _canBuy(SubscriptionPlan plan) =>
      (_usage?.canManageBilling ?? true) &&
      plan.isPaid &&
      plan.id != _current &&
      _current == SubscriptionPlan.freeId;
  String _cta(SubscriptionPlan plan) {
    if (plan.id == _current) {
      final end = _usage?.periodEnd;
      return end == null ? 'Current Plan' : 'Active until ${formatLongDate(end.toLocal())}';
    }
    if (plan.id == _renewal) return 'Renew Plan';
    return 'Get ${plan.name}';
  }

  String? _badge(SubscriptionPlan plan) {
    if (plan.id == _current) return 'Current plan';
    if (plan.id == _renewal) return 'Expired';
    return plan.id == SubscriptionPlan.plusId ? 'Recommended' : null;
  }

  Future<void> _choose(SubscriptionPlan plan) async {
    if (_choosing || !_canBuy(plan)) return;
    setState(() => _choosing = true);
    try {
      if (!await _refresh()) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Could not check your current plan. Please try again.',
              ),
            ),
          );
        }
        return;
      }
      if (!mounted || !_canBuy(plan)) return;
      if (_current == SubscriptionPlan.tripPassId &&
          plan.id == SubscriptionPlan.plusId) {
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Upgrade to Plus?'),
            content: const Text(
              'Your remaining Trip Pass validity will be replaced when your Plus payment succeeds. Your Plus month starts after payment is confirmed. If payment fails or is cancelled, your Trip Pass stays active until its original expiry.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Keep Trip Pass'),
              ),
              TextButton(
                key: const ValueKey('confirm-plus-upgrade'),
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Continue to Plus'),
              ),
            ],
          ),
        );
        if (confirmed != true || !mounted || !_canBuy(plan)) return;
      }
      await Navigator.of(context).push(
        SlidePageRoute<void>(
          slideRight: true,
          page: PaymentMethodScreen(plan: plan, service: widget.payments),
        ),
      );
      if (mounted) await _refresh();
    } finally {
      if (mounted) setState(() => _choosing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: scheme.surface,
      appBar: AppTopBar(
        title: 'Choose a Plan',
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          await _refresh();
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 32),
          children: [
            SubscriptionHeading(
              title: 'Find your perfect plan',
              subtitle:
                  'Explore your options and choose what works best for your trips.',
              foregroundColor: scheme.onSurface,
              secondaryColor: scheme.onSurfaceVariant,
            ),
            const SizedBox(height: 18),
            for (final plan in SubscriptionPlan.sorted(
              widget.plans,
            ).reversed) ...[
              PlanSelectionCard(
                plan: plan,
                badge: _badge(plan),
                buttonText: _cta(plan),
                unavailable: plan.id != _current && !_canBuy(plan),
                onChoose: _canBuy(plan)
                    ? () => _choose(plan)
                    : null,
              ),
              const SizedBox(height: 12),
            ],
          ],
        ),
      ),
    );
  }
}
