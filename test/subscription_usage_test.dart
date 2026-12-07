import 'package:anotara/features/profile/presentation/screens/subscription_screen.dart';
import 'package:anotara/features/subscription/presentation/screens/payment_method_screen.dart';
import 'package:anotara/models/payment_session.dart';
import 'package:anotara/models/subscription_plan.dart';
import 'package:anotara/models/subscription_usage.dart';
import 'package:anotara/services/payment_service.dart';
import 'package:anotara/services/subscription_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Same shape as the JSON returned by anotara_get_subscription_usage().
Map<String, dynamic> _usageJson({
  String planId = 'free',
  String planName = 'Free',
  String? periodEnd,
  bool ownsGroup = true,
}) => {
  'plan_id': planId,
  'plan_name': planName,
  'period_start': null,
  'period_end': periodEnd,
  'groups': {'used': ownsGroup ? 1 : 0, 'limit': 1},
  'active_trips': {'used': 0, 'limit': 1},
  'ai_generations': {
    'used': 2,
    'limit': 3,
    'period_start': '2026-12-01T00:00:00+08:00',
    'resets_at': '2027-01-01T00:00:00+08:00',
  },
  'members_per_group': {
    'limit': 8,
    'groups': [
      if (ownsGroup) {'group_id': 'g1', 'group_name': 'Barkada', 'used': 5},
    ],
  },
};

class _FakeService extends SubscriptionService {
  _FakeService(this._usage, {this.plansFail = false});

  final Future<SubscriptionUsage> Function() _usage;
  final bool plansFail;

  @override
  Future<SubscriptionUsage> fetchUsage() => _usage();

  @override
  Future<List<SubscriptionPlan>> fetchPlans() async {
    if (plansFail) throw Exception('offline');
    return SubscriptionPlan.fallbackCatalog;
  }
}

/// Pretends to be the database payment functions.
class _FakePayments extends PaymentService {
  _FakePayments({this.createError, this.statusOnCheck});

  final Object? createError;
  final PaymentStatus? statusOnCheck;
  int created = 0;

  PaymentSession _session(PaymentStatus status, {String? reason}) =>
      PaymentSession(
        id: 'pay-$created',
        planId: 'plus',
        amount: 199,
        status: status,
        reference: 'SIM-TEST000$created',
        qrPayload: 'ANOTARA-QRPH-TEST|SIM-TEST000$created|PHP|199.00',
        expiresAt: DateTime(2026, 12, 7, 15, 45),
        failureReason: reason,
        isTest: true,
      );

  @override
  Future<PaymentSession> createPayment(String planId) async {
    if (createError != null) throw createError!;
    created++;
    return _session(PaymentStatus.pending);
  }

  @override
  Future<PaymentSession> fetchStatus(String paymentId) async => _session(
    statusOnCheck ?? PaymentStatus.pending,
    reason: statusOnCheck == PaymentStatus.expired
        ? 'The QR code expired before payment was received'
        : null,
  );

  @override
  Future<PaymentSession> simulate(String paymentId, {required bool paid}) async =>
      paid
      ? _session(PaymentStatus.paid)
      : _session(PaymentStatus.failed, reason: 'Payment was declined (test).');
}

Future<void> _pumpPayment(WidgetTester tester, _FakePayments payments) async {
  tester.view.physicalSize = const Size(400, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final plus = SubscriptionPlan.find(SubscriptionPlan.fallbackCatalog, 'plus');
  await tester.pumpWidget(
    MaterialApp(home: PaymentMethodScreen(plan: plus, service: payments)),
  );
  await _settleFonts(tester);
}

_FakeService _serviceFor(Map<String, dynamic> json, {bool plansFail = false}) =>
    _FakeService(() async => SubscriptionUsage.fromMap(json), plansFail: plansFail);

Future<void> _settleFonts(WidgetTester tester) async {
  // Let google_fonts finish loading bundled fonts before settling. New
  // screens request more font weights, so wait twice.
  for (var i = 0; i < 2; i++) {
    await tester.runAsync(() async {
      await GoogleFonts.pendingFonts();
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();
  }
}

Future<void> _pumpScreen(WidgetTester tester, SubscriptionService service) async {
  tester.view.physicalSize = const Size(400, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: SubscriptionScreen(service: service)));
  await _settleFonts(tester);
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await _settleFonts(tester);
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  group('SubscriptionUsage.fromMap', () {
    test('reads every quota from the database JSON', () {
      final usage = SubscriptionUsage.fromMap(_usageJson());

      expect(usage.isFree, isTrue);
      expect(usage.groups.isAtLimit, isTrue);
      expect(usage.activeTrips.isAtLimit, isFalse);
      expect(usage.aiGenerations.label, '2 / 3');
      expect(usage.groupMembers.single.members.label, '5 / 8');
      expect(usage.canManageBilling, isTrue);
    });

    test('a user who created no group cannot manage billing', () {
      final usage = SubscriptionUsage.fromMap(_usageJson(ownsGroup: false));
      expect(usage.canManageBilling, isFalse);
    });

    test('a null limit means unlimited', () {
      const quota = QuotaUsage(used: 12);
      expect(quota.isUnlimited, isTrue);
      expect(quota.isAtLimit, isFalse);
      expect(quota.label, '12 / ∞');
    });
  });

  group('SubscriptionPlan', () {
    test('reads prices from the right column', () {
      final pass = SubscriptionPlan.fromMap({
        'id': 'trip_pass',
        'name': 'Trip Pass',
        'monthly_price': null,
        'trip_pass_price': '99.00',
        'max_groups': 1,
        'max_members_per_group': 8,
        'max_active_trips': 1,
        'ai_generations_per_month': 5,
      });
      expect(pass.priceLabel, '₱99 one-time');
      expect(pass.featureLines.last, ['5 AI itineraries', '30 days access only']);

      final plus = SubscriptionPlan.find(SubscriptionPlan.fallbackCatalog, 'plus');
      expect(plus.priceLabel, '₱199 / month');
      expect(plus.featureLines.first, ['10 groups', '20 members', '5 active trips']);
    });

    test('sorts Free, Trip Pass, Plus', () {
      final sorted = SubscriptionPlan.sorted(
        SubscriptionPlan.fallbackCatalog.reversed.toList(),
      );
      expect(sorted.map((p) => p.id), ['free', 'trip_pass', 'plus']);
    });
  });

  group('QuotaExceededException.from', () {
    test('recognises a plan-limit error from the database', () {
      const error = PostgrestException(
        message: 'Your Free plan allows 1 active group(s).',
        code: 'P0001',
        hint: 'quota_exceeded:groups',
      );
      expect(QuotaExceededException.from(error)!.quota, 'groups');
    });

    test('ignores other errors', () {
      const error = PostgrestException(message: 'boom', code: 'P0001');
      expect(QuotaExceededException.from(error), isNull);
      expect(QuotaExceededException.from(Exception('x')), isNull);
    });
  });

  group('Manage Subscription screen', () {
    testWidgets('Free organizer sees plan, 1 / 1 usage and upgrade card', (
      tester,
    ) async {
      await _pumpScreen(tester, _serviceFor(_usageJson()));

      expect(find.text('YOUR CURRENT PLAN'), findsOneWidget);
      expect(find.text('Free'), findsOneWidget);
      expect(find.text('ACTIVE'), findsOneWidget);
      expect(find.text("Groups you've created"), findsOneWidget);
      expect(find.text('1 / 1'), findsOneWidget);
      expect(find.text('0 / 1'), findsOneWidget);
      expect(find.text('2 / 3'), findsOneWidget);
      expect(find.text('PLAN EXPIRATION'), findsNothing);
      expect(find.text('Ready for more adventures?'), findsOneWidget);
    });

    testWidgets('members (no group created) never see billing', (tester) async {
      await _pumpScreen(tester, _serviceFor(_usageJson(ownsGroup: false)));

      expect(find.text('YOUR USAGE'), findsOneWidget);
      expect(find.text('Ready for more adventures?'), findsNothing);
      expect(find.byKey(const ValueKey('view-upgrade-plans')), findsNothing);
    });

    testWidgets('paid plan shows the access-until date', (tester) async {
      await _pumpScreen(
        tester,
        _serviceFor(
          _usageJson(
            planId: 'plus',
            planName: 'Plus',
            periodEnd: '2027-01-01T12:00:00+08:00',
          ),
        ),
      );

      expect(find.text('Plus'), findsOneWidget);
      expect(find.text('₱199 / month'), findsOneWidget);
      expect(find.text('PLAN EXPIRATION'), findsOneWidget);
      expect(find.text('January 1, 2027'), findsOneWidget);
    });

    testWidgets('uses the built-in plan list if plans cannot load', (
      tester,
    ) async {
      await _pumpScreen(tester, _serviceFor(_usageJson(), plansFail: true));
      expect(find.text('₱0'), findsOneWidget);
    });

    testWidgets('falls back gracefully when usage cannot load', (tester) async {
      await _pumpScreen(
        tester,
        _FakeService(() async => throw Exception('offline')),
      );
      expect(
        find.text('Usage is unavailable right now. Pull down to try again.'),
        findsOneWidget,
      );
    });
  });

  testWidgets('upgrade flow: Choose a Plan -> Review -> QR -> Success', (
    tester,
  ) async {
    final payments = _FakePayments();
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: SubscriptionScreen(
          service: _serviceFor(_usageJson()),
          payments: payments,
        ),
      ),
    );
    await _settleFonts(tester);

    // 01 -> 02
    await _tap(tester, find.byKey(const ValueKey('view-upgrade-plans')));
    expect(find.text('Find your perfect plan'), findsOneWidget);
    expect(find.text('CURRENT PLAN'), findsOneWidget);
    expect(find.text('RECOMMENDED'), findsOneWidget);
    // The current (Free) plan cannot be bought.
    expect(find.byKey(const ValueKey('plan-card-free')), findsNothing);

    // 02 -> 03
    await _tap(tester, find.byKey(const ValueKey('plan-card-plus')));
    expect(find.text('Almost there'), findsOneWidget);
    expect(find.text('SELECTED'), findsOneWidget);
    expect(find.text('Plus · 1 month'), findsOneWidget);
    expect(find.text('TOTAL DUE'), findsOneWidget);

    // 03 -> 04
    await _tap(tester, find.byKey(const ValueKey('review-continue')));
    expect(find.text('One last step'), findsOneWidget);
    expect(find.byKey(const ValueKey('payment-qr')), findsOneWidget);
    expect(find.text('₱199 · Ref SIM-TEST0001'), findsOneWidget);
    expect(find.text('TEST MODE'), findsOneWidget);
    expect(payments.created, 1);

    // 04 -> 05 (test-mode payment confirmed by the "database")
    await _tap(tester, find.byKey(const ValueKey('simulate-paid')));
    expect(find.text('Payment Successful!'), findsOneWidget);
    expect(
      find.text('Your ₱199 payment is confirmed. Your Plus plan is now active.'),
      findsOneWidget,
    );

    // "View Subscription" returns to Manage Subscription.
    await _tap(tester, find.byKey(const ValueKey('view-subscription')));
    expect(find.text('YOUR CURRENT PLAN'), findsOneWidget);
  });

  group('Payment Method screen', () {
    testWidgets('a failed payment keeps the plan and offers a new QR', (
      tester,
    ) async {
      final payments = _FakePayments();
      await _pumpPayment(tester, payments);

      await _tap(tester, find.byKey(const ValueKey('simulate-failed')));
      expect(find.text('Payment failed'), findsOneWidget);
      expect(find.textContaining('Your plan was not changed'), findsOneWidget);
      expect(find.text('Payment Successful!'), findsNothing);

      await _tap(tester, find.byKey(const ValueKey('payment-retry')));
      expect(payments.created, 2);
      expect(find.byKey(const ValueKey('payment-qr')), findsOneWidget);
    });

    testWidgets('an expired QR is reported when checking status', (
      tester,
    ) async {
      await _pumpPayment(
        tester,
        _FakePayments(statusOnCheck: PaymentStatus.expired),
      );

      await _tap(tester, find.byKey(const ValueKey('check-status')));
      expect(find.text('QR code expired'), findsOneWidget);
      expect(find.byKey(const ValueKey('payment-qr')), findsNothing);
    });

    testWidgets('a non-organizer sees the database reason', (tester) async {
      await _pumpPayment(
        tester,
        _FakePayments(
          createError: const PostgrestException(
            message: 'Only group organizers can buy a plan. Create a group first.',
            code: '42501',
            hint: 'payment_not_allowed:not_organizer',
          ),
        ),
      );

      expect(find.text("Payment couldn't start"), findsOneWidget);
      expect(
        find.text('Only group organizers can buy a plan. Create a group first.'),
        findsOneWidget,
      );
    });
  });

  test('PaymentSession.fromMap reads the database JSON', () {
    final p = PaymentSession.fromMap({
      'payment_id': 'abc',
      'plan_id': 'trip_pass',
      'amount': 99,
      'status': 'paid',
      'reference': 'SIM-1',
      'qr_payload': 'ANOTARA-QRPH-TEST|SIM-1|PHP|99.00',
      'expires_at': '2026-12-07T07:45:00+00:00',
      'paid_at': '2026-12-07T07:40:00+00:00',
      'plan_period_end': '2027-01-06T07:40:00+00:00',
      'is_test': true,
    });
    expect(p.status, PaymentStatus.paid);
    expect(p.amount, 99);
    expect(p.planPeriodEnd, DateTime.utc(2027, 1, 6, 7, 40));
    expect(p.isTest, isTrue);
  });
}
