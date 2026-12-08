/// The state of one subscription checkout.
enum PaymentStatus {
  /// Checkout is open, waiting for the user to pay.
  pending,

  /// Confirmed by the payment provider. The plan is now active.
  paid,

  /// Declined or cancelled. The plan did not change.
  failed,

  /// The checkout expired before it was paid. The plan did not change.
  expired,

  cancelled;

  static PaymentStatus parse(Object? value) => PaymentStatus.values.firstWhere(
    (s) => s.name == value,
    orElse: () => PaymentStatus.failed,
  );
}

/// One payment, as returned by the database functions
/// anotara_create_payment / anotara_get_payment_status / anotara_simulate_payment.
///
/// Holds no card or bank details: only the provider's reference and the QR
/// text to display.
class PaymentSession {
  const PaymentSession({
    required this.id,
    required this.planId,
    required this.amount,
    required this.status,
    required this.reference,
    this.qrPayload = '',
    this.checkoutUrl,
    required this.expiresAt,
    this.failureReason,
    this.planPeriodEnd,
    this.isTest = false,
  });

  factory PaymentSession.fromMap(Map<String, dynamic> map) => PaymentSession(
    id: map['payment_id'] as String,
    planId: map['plan_id'] as String,
    amount: num.parse('${map['amount']}').toDouble(),
    status: PaymentStatus.parse(map['status']),
    reference: map['reference'] as String,
    qrPayload: map['qr_payload'] as String? ?? '',
    checkoutUrl: map['checkout_url'] as String?,
    expiresAt: DateTime.parse(map['expires_at'] as String),
    failureReason: map['failure_reason'] as String?,
    planPeriodEnd: map['plan_period_end'] == null
        ? null
        : DateTime.parse(map['plan_period_end'] as String),
    isTest: map['is_test'] == true,
  );

  final String id;
  final String planId;
  final double amount;
  final PaymentStatus status;
  final String reference;
  final String qrPayload;
  final String? checkoutUrl;
  final DateTime expiresAt;
  final String? failureReason;

  /// When the plan bought by this payment ends (only once paid).
  final DateTime? planPeriodEnd;

  /// True while no real payment provider is connected ("simulated").
  final bool isTest;

  bool get isPending => status == PaymentStatus.pending;

  /// A verified capture can need reconciliation without replacing the active
  /// subscription (for example a late duplicate or downgrade payment).
  bool get requiresReview =>
      status == PaymentStatus.paid &&
      ((failureReason ?? '').startsWith('Late confirmation:') ||
          (failureReason ?? '').startsWith('Verified capture:'));
}
