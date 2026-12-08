/// A checkout return is navigation data only, never evidence of payment.
String? checkoutReturnPaymentId(Uri uri) {
  Uri route;
  if (uri.scheme == 'anotara-checkout' && uri.host == 'return') {
    route = uri;
  } else if (['http', 'https'].contains(uri.scheme) &&
      uri.fragment.startsWith('/payment-return?')) {
    route = Uri.parse(uri.fragment);
  } else {
    return null;
  }
  final id = route.queryParameters['payment_id'];
  if (id == null ||
      !RegExp(
        r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
      ).hasMatch(id)) {
    return null;
  }
  return id;
}
