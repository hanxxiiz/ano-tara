import 'package:flutter_test/flutter_test.dart';
import 'package:anotara/services/checkout_return.dart';

void main() {
  const id = '00000000-0000-0000-0000-000000000001';
  test(
    'mobile and localhost web success/cancel returns resolve only a payment ID',
    () {
      for (final outcome in ['success', 'cancel']) {
        expect(
          checkoutReturnPaymentId(
            Uri.parse(
              'anotara-checkout://return?payment_id=$id&outcome=$outcome',
            ),
          ),
          id,
        );
        expect(
          checkoutReturnPaymentId(
            Uri.parse(
              'http://localhost:5000/#/payment-return?payment_id=$id&outcome=$outcome',
            ),
          ),
          id,
        );
      }
    },
  );
  test('unrelated links and invalid IDs are rejected', () {
    expect(
      checkoutReturnPaymentId(
        Uri.parse('io.supabase.anotara://signup-callback?payment_id=$id'),
      ),
      isNull,
    );
    expect(
      checkoutReturnPaymentId(
        Uri.parse('anotara-checkout://return?payment_id=invalid&status=paid'),
      ),
      isNull,
    );
    expect(
      checkoutReturnPaymentId(
        Uri.parse('https://localhost/?payment_id=$id&status=paid'),
      ),
      isNull,
    );
  });
}
