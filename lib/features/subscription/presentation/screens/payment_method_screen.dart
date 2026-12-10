import 'dart:async';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../../components/atoms/app_button.dart';
import '../../../../components/organisms/app_top_bar.dart';
import '../../../../core/theme/slide_page_route.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_typography.dart';
import '../../../../models/payment_session.dart';
import '../../../../models/subscription_plan.dart';
import '../../../../services/payment_service.dart';
import '../widgets/secure_checkout_details.dart';
import 'payment_success_screen.dart';

/// The app never interprets a return URL as proof of payment.
class PaymentMethodScreen extends StatefulWidget {
  const PaymentMethodScreen({
    super.key,
    this.plan,
    this.paymentId,
    this.service,
    this.pollInterval = const Duration(seconds: 3),
    this.openCheckout,
  }) : assert(plan != null || paymentId != null);
  final SubscriptionPlan? plan;
  final String? paymentId;
  final PaymentService? service;
  final Duration pollInterval;
  final Future<bool> Function(Uri)? openCheckout;
  @override
  State<PaymentMethodScreen> createState() => _PaymentMethodScreenState();
}

class _PaymentMethodScreenState extends State<PaymentMethodScreen>
    with WidgetsBindingObserver {
  late final PaymentService _service = widget.service ?? PaymentService();
  PaymentSession? _payment;
  String? _error;
  bool _busy = true, _checking = false, _finished = false;
  bool _opening = false, _openedCheckout = false;
  Timer? _poller;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _start();
  }

  @override
  void dispose() {
    _poller?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  Future<void> _start() async {
    _poller?.cancel();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final payment = widget.paymentId != null
          ? await _service.fetchStatus(widget.paymentId!)
          : await _service.createPayment(widget.plan!.id);
      if (!mounted) return;
      setState(() {
        _payment = payment;
        _busy = false;
      });
      _apply(payment);
      if (payment.isPending) {
        _poller = Timer.periodic(widget.pollInterval, (_) => _check());
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error =
              PaymentNotAllowedException.from(error)?.message ??
              'Checkout is unavailable. Please try again.';
        });
      }
    }
  }

  void _apply(PaymentSession payment) {
    if (!mounted || _finished) return;
    if (_payment != null && !_payment!.isPending && payment.isPending) return;
    setState(() {
      _payment = payment;
    });
    if (payment.status == PaymentStatus.paid) {
      _finished = true;
      _poller?.cancel();
      if (payment.requiresReview) return;
      Navigator.of(context).pushReplacement(
        SlidePageRoute<void>(
          slideRight: true,
          page: PaymentSuccessScreen(
            plan: SubscriptionPlan.find(
              SubscriptionPlan.fallbackCatalog,
              payment.planId,
            ),
          ),
        ),
      );
    } else if (!payment.isPending) {
      _poller?.cancel();
    }
  }

  Future<void> _check() async {
    if (_payment == null || !_payment!.isPending || _checking || _finished) {
      return;
    }
    _checking = true;
    try {
      final latest = await _service.fetchStatus(_payment!.id);
      if (mounted) {
        setState(() => _error = null);
        _apply(latest);
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'We could not verify your payment yet. Please check again.',
        );
      }
    } finally {
      _checking = false;
    }
  }

  Future<void> _open() async {
    if (_opening || _busy || _payment?.isPending != true) return;
    final uri = Uri.tryParse(_payment?.checkoutUrl ?? '');
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.userInfo.isNotEmpty ||
        !const [
          'dev.xen.to',
          'checkout-staging.xendit.co',
        ].contains(uri.host)) {
      setState(() => _error = 'A secure checkout link is unavailable.');
      return;
    }
    setState(() => _opening = true);
    try {
      final opened =
          await (widget.openCheckout?.call(uri) ??
              launchUrl(
                uri,
                mode: LaunchMode.externalApplication,
                webOnlyWindowName: '_self',
              ));
      if (opened && mounted) setState(() => _openedCheckout = true);
      if (!opened && mounted) {
        setState(() => _error = 'Could not open checkout. Please try again.');
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not open checkout. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  Future<void> _cancel() async {
    if (_payment == null || _busy || _opening) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Cancel checkout?'),
        content: const Text('You can start a new checkout later.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep checkout'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Cancel checkout'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      final result = await _service.cancelPayment(_payment!.id);
      _apply(result);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Cancellation could not be confirmed. Check your payment status.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final payment = _payment;
    final pending = payment?.isPending == true;
    final plan = payment == null
        ? widget.plan
        : SubscriptionPlan.find(
            SubscriptionPlan.fallbackCatalog,
            payment.planId,
          );
    final closedMessage = switch (payment?.status) {
      PaymentStatus.paid when payment!.requiresReview => 'Payment received',
      PaymentStatus.expired => 'Checkout expired',
      PaymentStatus.cancelled => 'Checkout cancelled',
      PaymentStatus.failed => 'Payment unsuccessful',
      _ => null,
    };
    return Scaffold(
      backgroundColor: AppColors.white,
      appBar: const AppTopBar(title: 'Secure checkout'),
      body: _busy
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              physics: const NeverScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              children: [
                if (closedMessage != null) ...[
                  Text(closedMessage, style: AppTypography.h3),
                  const SizedBox(height: 8),
                  Text(
                    payment?.requiresReview == true
                        ? 'Your existing plan remains active. This payment needs review. Please contact support before making another payment.'
                        : 'Return to the plan list to start a new checkout.',
                    style: AppTypography.bodySmall,
                  ),
                  const SizedBox(height: 16),
                ],
                if (plan != null) ...[
                  SecureCheckoutSummary(
                    plan: plan,
                    amount: payment?.amount ?? plan.price,
                  ),
                  const SizedBox(height: 20),
                ],
                SecureCheckoutMethods(isTest: payment?.isTest == true),
                if (_error != null) ...[
                  const SizedBox(height: 14),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      _error!,
                      key: const ValueKey('payment-error'),
                      style: AppTypography.bodySmall.copyWith(
                        color: AppColors.semanticRed,
                      ),
                    ),
                  ),
                ],
                if (pending &&
                    (_openedCheckout ||
                        widget.paymentId != null ||
                        _error != null))
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      key: const ValueKey('check-status'),
                      onPressed: _checking ? null : _check,
                      child: const Text('Check payment status'),
                    ),
                  ),
              ],
            ),
      bottomNavigationBar: _busy ? null : SafeArea(
        minimum: const EdgeInsets.fromLTRB(14, 6, 14, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (pending) ...[
              AppButton(
                key: const ValueKey('open-checkout'),
                text: 'Continue to payment',
                isLoading: _opening,
                onPressed: pending && !_busy ? _open : null,
              ),
              const SizedBox(height: 6),
              AppButton(
                key: const ValueKey('cancel-checkout'),
                text: 'Cancel checkout',
                variant: AppButtonVariant.secondary,
                isLoading: _busy && payment != null,
                onPressed: pending && !_busy && !_opening ? _cancel : null,
              ),
            ] else if (!_busy && payment == null)
              AppButton(
                key: const ValueKey('payment-retry'),
                text: 'Try again',
                onPressed: _start,
              )
            else if (!_busy)
              AppButton(
                text: 'Back to plans',
                onPressed: () => Navigator.of(context).maybePop(),
              ),
          ],
        ),
      ),
    );
  }
}
