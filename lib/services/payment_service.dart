import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:flutter/foundation.dart';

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
    if (error is PaymentNotAllowedException) return error;
    if (error is FunctionException && error.details is Map) {
      final details = error.details as Map;
      final hint = details['hint'];
      if (hint is String && hint.startsWith('payment_not_allowed:')) {
        return PaymentNotAllowedException(
          hint.substring('payment_not_allowed:'.length),
          details['error']?.toString() ?? 'Payment is unavailable.',
        );
      }
    }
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

/// Starts Hosted Checkout and verifies its status on the server.
///
/// The database sets the price, checks who may pay, and only activates a plan
/// after the payment is confirmed. The app never decides any of that.
class PaymentService {
  PaymentService([SupabaseClient? client]) : _clientOverride = client;

  final SupabaseClient? _clientOverride;

  SupabaseClient get _client => _clientOverride ?? Supabase.instance.client;

  Future<PaymentSession> createPayment(String planId) => _call('create', {
    'plan_id': planId,
    'return_url': kIsWeb
        ? Uri.base.replace(query: '', fragment: '').toString()
        : 'mobile',
  });

  Future<PaymentSession> fetchStatus(String paymentId) =>
      _call('status', {'payment_id': paymentId});

  Future<PaymentSession> cancelPayment(String paymentId) =>
      _call('cancel', {'payment_id': paymentId});

  Future<PaymentSession> _call(
    String action,
    Map<String, dynamic> params,
  ) async {
    final response = await _client.functions.invoke(
      'payments',
      body: {'action': action, ...params},
    );
    return PaymentSession.fromMap(
      Map<String, dynamic>.from(response.data as Map),
    );
  }
}
