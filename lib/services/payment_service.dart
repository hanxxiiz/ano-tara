import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/payment_session.dart';

/// Thrown when the database refuses to start a payment, for example because
/// the user is not a group organizer or already has that plan.
///
/// [reason] is one of: not_organizer, invalid_plan, already_active,
/// provider_unavailable.
class PaymentNotAllowedException implements Exception {
  const PaymentNotAllowedException(this.reason, this.message);

  final String reason;
  final String message;

  static PaymentNotAllowedException? from(Object error) {
    if (error is PostgrestException) {
      final hint = error.hint ?? '';
      if (hint.startsWith('payment_not_allowed:')) {
        return PaymentNotAllowedException(
          hint.substring('payment_not_allowed:'.length),
          error.message,
        );
      }
    }
    return null;
  }

  @override
  String toString() => message;
}

/// Starts QR Ph payments and checks their status.
///
/// The database sets the price, checks who may pay, and only activates a plan
/// after the payment is confirmed. The app never decides any of that.
class PaymentService {
  PaymentService([SupabaseClient? client]) : _clientOverride = client;

  final SupabaseClient? _clientOverride;

  SupabaseClient get _client => _clientOverride ?? Supabase.instance.client;

  Future<PaymentSession> createPayment(String planId) =>
      _call('anotara_create_payment', {'p_plan_id': planId});

  Future<PaymentSession> fetchStatus(String paymentId) =>
      _call('anotara_get_payment_status', {'p_payment_id': paymentId});

  /// TEST MODE ONLY (no real provider yet): acts like the bank app and
  /// reports the payment as paid or failed.
  Future<PaymentSession> simulate(String paymentId, {required bool paid}) =>
      _call('anotara_simulate_payment', {
        'p_payment_id': paymentId,
        'p_outcome': paid ? 'paid' : 'failed',
      });

  Future<PaymentSession> _call(String fn, Map<String, dynamic> params) async {
    final result = await _client.rpc(fn, params: params);
    return PaymentSession.fromMap(Map<String, dynamic>.from(result as Map));
  }
}
