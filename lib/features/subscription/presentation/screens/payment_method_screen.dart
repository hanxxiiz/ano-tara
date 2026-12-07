import 'dart:async';

import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../../components/atoms/app_button.dart';
import '../../../../components/organisms/app_top_bar.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_typography.dart';
import '../../../../models/payment_session.dart';
import '../../../../models/subscription_plan.dart';
import '../../../../services/payment_service.dart';
import '../widgets/subscription_widgets.dart';
import 'payment_success_screen.dart';

/// Figma 04 - Payment Method (QR Ph).
///
/// 1. Asks the database to start a payment (it sets the price and checks the
///    user is an organizer) and shows the returned QR.
/// 2. Checks the status every few seconds (and on "I've paid").
/// 3. Paid -> Payment Successful. Failed / expired -> message + new QR.
///
/// While no real provider is connected the payment is a TEST payment and the
/// screen shows buttons that act as the bank app.
class PaymentMethodScreen extends StatefulWidget {
  const PaymentMethodScreen({
    super.key,
    required this.plan,
    this.service,
    this.pollInterval = const Duration(seconds: 3),
  });

  final SubscriptionPlan plan;
  final PaymentService? service;
  final Duration pollInterval;

  @override
  State<PaymentMethodScreen> createState() => _PaymentMethodScreenState();
}

class _PaymentMethodScreenState extends State<PaymentMethodScreen> {
  late final PaymentService _service = widget.service ?? PaymentService();

  PaymentSession? _payment;
  String? _error;
  bool _busy = true;
  Timer? _poller;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    _poller?.cancel();
    super.dispose();
  }

  Future<void> _start() async {
    _poller?.cancel();
    setState(() {
      _busy = true;
      _error = null;
      _payment = null;
    });
    try {
      final payment = await _service.createPayment(widget.plan.id);
      if (!mounted) return;
      setState(() {
        _payment = payment;
        _busy = false;
      });
      _poller = Timer.periodic(widget.pollInterval, (_) => _check());
    } catch (e) {
      debugPrint('Could not start payment: $e');
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error =
            PaymentNotAllowedException.from(e)?.message ??
            "We couldn't start the payment. Check your connection and try again.";
      });
    }
  }

  Future<void> _check() async {
    final payment = _payment;
    if (payment == null || !payment.isPending || _checking) return;
    _checking = true;
    try {
      _apply(await _service.fetchStatus(payment.id));
    } catch (e) {
      debugPrint('Payment status check failed: $e');
    } finally {
      _checking = false;
    }
  }

  Future<void> _simulate({required bool paid}) async {
    final payment = _payment;
    if (payment == null) return;
    setState(() => _busy = true);
    try {
      _apply(await _service.simulate(payment.id, paid: paid));
    } catch (e) {
      debugPrint('Test payment failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _apply(PaymentSession latest) {
    if (!mounted) return;
    if (latest.status == PaymentStatus.paid) {
      _poller?.cancel();
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => PaymentSuccessScreen(plan: widget.plan),
        ),
      );
      return;
    }
    if (!latest.isPending) _poller?.cancel();
    // Only rebuild when something actually changed.
    if (latest.status != _payment?.status) setState(() => _payment = latest);
  }

  @override
  Widget build(BuildContext context) {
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
          ..._body(context),
        ],
      ),
    );
  }

  List<Widget> _body(BuildContext context) {
    final payment = _payment;
    if (_error != null) {
      return [
        _StatusMessage(
          key: const ValueKey('payment-error'),
          icon: Iconsax.info_circle5,
          title: "Payment couldn't start",
          message: _error!,
        ),
        const SizedBox(height: 18),
        AppButton(
          key: const ValueKey('payment-retry'),
          text: 'Try again',
          onPressed: _start,
        ),
      ];
    }
    if (payment == null) {
      return const [
        Padding(
          padding: EdgeInsets.only(top: 60),
          child: Center(child: CircularProgressIndicator()),
        ),
      ];
    }
    if (!payment.isPending) {
      final expired = payment.status == PaymentStatus.expired;
      return [
        _StatusMessage(
          key: ValueKey('payment-${payment.status.name}'),
          icon: expired ? Iconsax.timer_15 : Iconsax.close_circle5,
          title: expired ? 'QR code expired' : 'Payment failed',
          message:
              '${payment.failureReason ?? 'The payment was not completed.'} '
              'Your plan was not changed and you were not charged.',
        ),
        const SizedBox(height: 18),
        AppButton(
          key: const ValueKey('payment-retry'),
          text: 'Generate a new QR code',
          onPressed: _start,
        ),
      ];
    }

    Widget step(String text) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text(
        text,
        style: AppTypography.bodySmall.copyWith(color: AppColors.secondaryDark),
      ),
    );
    final until = TimeOfDay.fromDateTime(payment.expiresAt.toLocal());

    return [
      Center(
        child: Semantics(
          label: 'QR Ph payment code for ${widget.plan.name}',
          child: Container(
            key: const ValueKey('payment-qr'),
            width: 210,
            height: 210,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.semanticYellow,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.secondaryDark, width: 2),
              boxShadow: const [
                BoxShadow(color: AppColors.secondaryDark, offset: Offset(0, 4)),
              ],
            ),
            child: Container(
              color: AppColors.white,
              child: QrImageView(
                data: payment.qrPayload,
                padding: const EdgeInsets.all(6),
                backgroundColor: AppColors.white,
              ),
            ),
          ),
        ),
      ),
      const SizedBox(height: 14),
      Text(
        '${formatPeso(payment.amount)} · Ref ${payment.reference}',
        textAlign: TextAlign.center,
        style: AppTypography.bodySmall.copyWith(
          color: AppColors.secondaryDark,
          fontWeight: FontWeight.w600,
        ),
      ),
      const SizedBox(height: 4),
      Text(
        'Waiting for payment · QR valid until ${until.format(context)}',
        key: const ValueKey('payment-waiting'),
        textAlign: TextAlign.center,
        style: AppTypography.caption.copyWith(color: AppColors.secondaryDark),
      ),
      const SizedBox(height: 22),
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
      const SizedBox(height: 18),
      AppButton(
        key: const ValueKey('check-status'),
        text: "I've paid · Check status",
        variant: AppButtonVariant.secondary,
        isLoading: _busy,
        onPressed: _check,
      ),
      if (payment.isTest) ...[
        const SizedBox(height: 24),
        _TestModePanel(
          busy: _busy,
          onPaid: () => _simulate(paid: true),
          onFailed: () => _simulate(paid: false),
        ),
      ],
    ];
  }
}

class _StatusMessage extends StatelessWidget {
  const _StatusMessage({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Icon(icon, size: 72, color: AppColors.primaryOrange),
      const SizedBox(height: 12),
      Text(
        title,
        textAlign: TextAlign.center,
        style: AppTypography.h4.copyWith(fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 6),
      Text(
        message,
        textAlign: TextAlign.center,
        style: AppTypography.bodySmall.copyWith(color: AppColors.secondaryDark),
      ),
    ],
  );
}

/// Shown only for TEST payments (no real provider connected yet). The
/// buttons ask the database to treat the payment as paid or failed, exactly
/// like a real provider's webhook would.
class _TestModePanel extends StatelessWidget {
  const _TestModePanel({
    required this.busy,
    required this.onPaid,
    required this.onFailed,
  });

  final bool busy;
  final VoidCallback onPaid;
  final VoidCallback onFailed;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: AppColors.secondaryDark, width: 1.5),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'TEST MODE',
          style: AppTypography.caption.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(
          'No real payment provider is connected yet. Use these buttons to '
          'act as the bank app.',
          style: AppTypography.caption.copyWith(color: AppColors.secondaryDark),
        ),
        const SizedBox(height: 12),
        AppButton(
          key: const ValueKey('simulate-paid'),
          text: 'Simulate successful payment',
          size: AppButtonSize.small,
          isDisabled: busy,
          onPressed: onPaid,
        ),
        const SizedBox(height: 8),
        AppButton(
          key: const ValueKey('simulate-failed'),
          text: 'Simulate failed payment',
          variant: AppButtonVariant.ghost,
          size: AppButtonSize.small,
          isDisabled: busy,
          onPressed: onFailed,
        ),
      ],
    ),
  );
}
