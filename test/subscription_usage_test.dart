import 'dart:async';
import 'package:anotara/features/profile/presentation/screens/subscription_screen.dart';
import 'package:anotara/app_routes.dart';
import 'package:anotara/features/subscription/presentation/screens/payment_method_screen.dart';
import 'package:anotara/features/subscription/presentation/screens/choose_plan_screen.dart';
import 'package:anotara/features/subscription/presentation/widgets/plan_selection_card.dart';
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
  _FakePayments({
    this.createError,
    this.statusOnCheck,
    this.creationGate,
    this.reviewReason,
  });
  final String? reviewReason;
  final Completer<void>? creationGate;

  final Object? createError;
  PaymentStatus? statusOnCheck;
  int created = 0;
  String _planId = 'plus';

  PaymentSession _session(PaymentStatus status, {String? reason}) =>
      PaymentSession(
        id: 'pay-$created',
        planId: _planId,
        amount: _planId == 'trip_pass' ? 99 : 199,
        status: status,
        reference: 'SIM-TEST000$created',
        checkoutUrl: 'https://dev.xen.to/test-checkout',
        expiresAt: DateTime(2026, 12, 7, 15, 45),
        failureReason: reason ?? reviewReason,
        isTest: true,
      );

  @override
  Future<PaymentSession> createPayment(String planId) async {
    if (creationGate != null) await creationGate!.future;
    if (createError != null) throw createError!;
    created++;
    _planId = planId;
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
  Future<PaymentSession> cancelPayment(String paymentId) async =>
      _session(PaymentStatus.cancelled);
}

Future<void> _pumpPayment(WidgetTester tester, _FakePayments payments) async {
  tester.view.physicalSize = const Size(400, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final plus = SubscriptionPlan.find(SubscriptionPlan.fallbackCatalog, 'plus');
  await tester.pumpWidget(
    MaterialApp(
      home: PaymentMethodScreen(plan: plus, service: payments),
    ),
  );
  await _settleFonts(tester);
}

_FakeService _serviceFor(Map<String, dynamic> json, {bool plansFail = false}) =>
    _FakeService(
      () async => SubscriptionUsage.fromMap(json),
      plansFail: plansFail,
    );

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

Future<void> _pumpScreen(
  WidgetTester tester,
  SubscriptionService service,
) async {
  tester.view.physicalSize = const Size(400, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(home: SubscriptionScreen(service: service)),
  );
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
      expect(pass.featureLines.last, [
        '5 AI itineraries',
        '30 days access only',
      ]);

      final plus = SubscriptionPlan.find(
        SubscriptionPlan.fallbackCatalog,
        'plus',
      );
      expect(plus.priceLabel, '₱199 / month');
      expect(plus.featureLines.first, [
        '10 groups',
        '20 members',
        '5 active trips',
      ]);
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

  testWidgets(
    'upgrade flow: Choose a Plan -> Secure checkout -> verified success',
    (tester) async {
      final payments = _FakePayments();
      tester.view.physicalSize = const Size(400, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          routes: {
            AppRoutes.subscription: (_) => SubscriptionScreen(
              service: _serviceFor(_usageJson()),
              payments: payments,
            ),
          },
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
      expect(
        tester
            .widget<TextButton>(find.byKey(const ValueKey('plan-card-free')))
            .onPressed,
        isNull,
      );

      // Choosing a paid plan goes directly to checkout and reserves once.
      await _tap(tester, find.byKey(const ValueKey('plan-card-plus')));
      expect(find.text('Secure checkout'), findsOneWidget);
      expect(find.text('Almost there'), findsNothing);
      expect(find.byKey(const ValueKey('review-continue')), findsNothing);
      expect(find.text('1 month plan'), findsOneWidget);
      expect(find.text('Total due'), findsOneWidget);
      expect(find.byKey(const ValueKey('open-checkout')), findsOneWidget);
      expect(find.text('TEST MODE'), findsOneWidget);
      expect(payments.created, 1);

      // Polling confirms success; rendering/returning alone cannot activate it.
      payments.statusOnCheck = PaymentStatus.paid;
      await tester.pump(const Duration(seconds: 3));
      await _settleFonts(tester);
      expect(find.text('Payment Successful!'), findsOneWidget);
      expect(
        find.text(
          'Your Plus plan is now active. Get ready for more adventures!',
        ),
        findsOneWidget,
      );

      // "View Subscription" returns to Manage Subscription.
      await _tap(tester, find.byKey(const ValueKey('view-subscription')));
      expect(find.text('YOUR CURRENT PLAN'), findsOneWidget);
    },
  );

  group('Choose a Plan states', () {
    final cases = [
      (
        'free',
        'free',
        null,
        ['Current Plan', 'Get Plus', 'Get Trip Pass'],
        [false, true, true],
      ),
      (
        'active Plus',
        'plus',
        null,
        ['Free Plan', 'Current Plan', 'Already Covered by Plus'],
        [false, false, false],
      ),
      (
        'active Trip Pass',
        'trip_pass',
        null,
        ['Free Plan', 'Upgrade to Plus', 'Current Plan'],
        [false, true, false],
      ),
      (
        'expired Plus',
        'free',
        'plus',
        ['Current Plan', 'Renew Plan', 'Get Trip Pass'],
        [false, true, true],
      ),
      (
        'expired Trip Pass',
        'free',
        'trip_pass',
        ['Current Plan', 'Get Plus', 'Renew Plan'],
        [false, true, true],
      ),
    ];
    for (final dark in [false, true]) {
      for (final c in cases) {
        testWidgets(
          '${c.$1} eligibility and opacity in ${dark ? "dark" : "light"} mode',
          (tester) async {
            tester.view.physicalSize = const Size(500, 1800);
            tester.view.devicePixelRatio = 1;
            addTearDown(tester.view.reset);
            final json = _usageJson(
              planId: c.$2,
              periodEnd: c.$2 == 'free' ? null : '2030-01-01T00:00:00Z',
            );
            json['last_expired_plan_id'] = c.$3;
            json['last_expired_at'] = c.$3 == null
                ? null
                : '2020-01-01T00:00:00Z';
            await tester.pumpWidget(
              MaterialApp(
                theme: dark ? ThemeData.dark() : ThemeData.light(),
                home: ChoosePlanScreen(
                  plans: SubscriptionPlan.fallbackCatalog,
                  currentPlanId: c.$2,
                  usage: SubscriptionUsage.fromMap(json),
                  payments: _FakePayments(),
                ),
              ),
            );
            await _settleFonts(tester);
            final ids = ['free', 'plus', 'trip_pass'];
            for (var i = 0; i < ids.length; i++) {
              final button = tester.widget<TextButton>(
                find.byKey(ValueKey('plan-card-${ids[i]}')),
              );
              expect((button.child as Text).data, c.$4[i]);
              expect(button.onPressed != null, c.$5[i]);
              final card = find.byWidgetPredicate(
                (w) => w is PlanSelectionCard && w.plan.id == ids[i],
              );
              final opacity = tester
                  .widget<Opacity>(
                    find
                        .descendant(of: card, matching: find.byType(Opacity))
                        .first,
                  )
                  .opacity;
              expect(opacity, ids[i] == c.$2 || c.$5[i] ? 1 : 0.65);
            }
            expect(find.byType(PlanSelectionCard), findsNWidgets(3));
            expect(
              find.text('EXPIRED'),
              c.$3 == null ? findsNothing : findsOneWidget,
            );
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
    testWidgets(
      'Trip Pass upgrade requires confirmation before reserving checkout',
      (tester) async {
        tester.view.physicalSize = const Size(500, 1800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final payments = _FakePayments();
        final usage = SubscriptionUsage.fromMap(
          _usageJson(planId: 'trip_pass', periodEnd: '2030-01-01T00:00:00Z'),
        );
        await tester.pumpWidget(
          MaterialApp(
            home: ChoosePlanScreen(
              plans: SubscriptionPlan.fallbackCatalog,
              currentPlanId: 'trip_pass',
              usage: usage,
              payments: payments,
            ),
          ),
        );
        await _settleFonts(tester);
        await _tap(tester, find.byKey(const ValueKey('plan-card-plus')));
        expect(
          find.textContaining('remaining Trip Pass validity will be replaced'),
          findsOneWidget,
        );
        expect(payments.created, 0);
        await _tap(tester, find.text('Keep Trip Pass'));
        expect(payments.created, 0);
        await _tap(tester, find.byKey(const ValueKey('plan-card-plus')));
        await _tap(tester, find.byKey(const ValueKey('confirm-plus-upgrade')));
        expect(payments.created, 1);
        expect(find.text('Secure checkout'), findsOneWidget);
      },
    );
    testWidgets(
      'renewal opens the existing hosted checkout at the normal price',
      (tester) async {
        tester.view.physicalSize = const Size(500, 1800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final json = _usageJson();
        json['last_expired_plan_id'] = 'trip_pass';
        json['last_expired_at'] = '2020-01-01T00:00:00Z';
        final payments = _FakePayments();
        await tester.pumpWidget(
          MaterialApp(
            home: ChoosePlanScreen(
              plans: SubscriptionPlan.fallbackCatalog,
              currentPlanId: 'free',
              usage: SubscriptionUsage.fromMap(json),
              payments: payments,
            ),
          ),
        );
        await _settleFonts(tester);
        await _tap(tester, find.byKey(const ValueKey('plan-card-trip_pass')));
        expect(payments.created, 1);
        expect(find.text('Secure checkout'), findsOneWidget);
        expect(find.text('30 days plan'), findsOneWidget);
        expect(find.text('Upgrade to Plus?'), findsNothing);
      },
    );
    testWidgets('expiration refreshes current and renewal states while open', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(500, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var now = DateTime.utc(2026, 12, 8);
      final end = now.add(const Duration(seconds: 3));
      var refreshes = 0;
      final usage = SubscriptionUsage.fromMap(
        _usageJson(planId: 'plus', periodEnd: end.toIso8601String()),
      );
      final service = _FakeService(() async {
        refreshes++;
        return usage;
      });
      await tester.pumpWidget(
        MaterialApp(
          home: ChoosePlanScreen(
            plans: SubscriptionPlan.fallbackCatalog,
            currentPlanId: 'plus',
            usage: usage,
            subscriptions: service,
            now: () => now,
            payments: _FakePayments(),
          ),
        ),
      );
      await _settleFonts(tester);
      expect(find.text('Renew Plan'), findsNothing);
      now = now.add(const Duration(seconds: 4));
      await tester.pump(const Duration(seconds: 4));
      await _settleFonts(tester);
      expect(find.text('Renew Plan'), findsOneWidget);
      expect(find.text('EXPIRED'), findsOneWidget);
      expect(refreshes, greaterThan(0));
      expect(
        tester
            .widget<TextButton>(find.byKey(const ValueKey('plan-card-free')))
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<TextButton>(find.byKey(const ValueKey('plan-card-plus')))
            .onPressed,
        isNotNull,
      );
    });
  });

  group('Payment Method screen', () {
    testWidgets(
      'review-only verified capture does not claim a new plan was activated',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: PaymentMethodScreen(
              paymentId: 'existing',
              service: _FakePayments(
                statusOnCheck: PaymentStatus.paid,
                reviewReason:
                    'Verified capture: active plan retained; review required',
              ),
            ),
          ),
        );
        await _settleFonts(tester);
        expect(find.text('Payment received'), findsOneWidget);
        expect(
          find.textContaining('Your existing plan remains active'),
          findsOneWidget,
        );
        expect(find.text('Payment Successful!'), findsNothing);
      },
    );
    testWidgets('pending checkout loader is centered in the available screen', (
      tester,
    ) async {
      final gate = Completer<void>();
      await tester.pumpWidget(
        MaterialApp(
          home: PaymentMethodScreen(
            plan: SubscriptionPlan.fallbackCatalog.last,
            service: _FakePayments(creationGate: gate),
          ),
        ),
      );
      await tester.pump();
      final loader = tester.getCenter(find.byType(CircularProgressIndicator));
      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
      final top = tester.getBottomLeft(find.byType(AppBar)).dy;
      final bottom = tester
          .getTopLeft(find.byWidget(scaffold.bottomNavigationBar!))
          .dy;
      expect(
        loader.dx,
        closeTo(
          tester.view.physicalSize.width / tester.view.devicePixelRatio / 2,
          1,
        ),
      );
      expect(loader.dy, closeTo((top + bottom) / 2, 1));
      expect(find.byType(LinearProgressIndicator), findsNothing);
      gate.complete();
      await _settleFonts(tester);
    });
    testWidgets(
      'Trip Pass opens checkout directly and keeps both actions visible on a narrow phone',
      (tester) async {
        tester.view.physicalSize = const Size(355, 755);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final payments = _FakePayments();
        await tester.pumpWidget(
          MaterialApp(
            home: ChoosePlanScreen(
              plans: SubscriptionPlan.fallbackCatalog,
              currentPlanId: 'free',
              payments: payments,
            ),
          ),
        );
        await _settleFonts(tester);
        await _tap(tester, find.byKey(const ValueKey('plan-card-trip_pass')));
        expect(find.text('Secure checkout'), findsOneWidget);
        expect(find.text('30 days plan'), findsOneWidget);
        expect(find.text('Almost there'), findsNothing);
        expect(payments.created, 1);
        for (final key in ['open-checkout', 'cancel-checkout']) {
          final button = find.byKey(ValueKey(key));
          expect(button.hitTestable(), findsOneWidget);
          expect(tester.getBottomRight(button).dy, lessThanOrEqualTo(755));
        }
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'verified cold return can open subscription when none exists in the navigation stack',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: PaymentMethodScreen(
              paymentId: 'existing',
              service: _FakePayments(statusOnCheck: PaymentStatus.paid),
            ),
            routes: {
              AppRoutes.subscription: (_) =>
                  const Scaffold(body: Text('Subscription destination')),
            },
          ),
        );
        await _settleFonts(tester);
        expect(find.text('Payment Successful!'), findsOneWidget);
        await _tap(tester, find.byKey(const ValueKey('view-subscription')));
        expect(find.text('Subscription destination'), findsOneWidget);
      },
    );

    testWidgets('opens the returned hosted URL and does not simulate payment', (
      tester,
    ) async {
      final payments = _FakePayments();
      Uri? opened;
      await tester.pumpWidget(
        MaterialApp(
          home: PaymentMethodScreen(
            plan: SubscriptionPlan.fallbackCatalog.last,
            service: payments,
            openCheckout: (uri) async {
              opened = uri;
              return true;
            },
          ),
        ),
      );
      await _settleFonts(tester);
      await _tap(tester, find.byKey(const ValueKey('open-checkout')));
      expect(opened.toString(), 'https://dev.xen.to/test-checkout');
      expect(find.byKey(const ValueKey('simulate-paid')), findsNothing);
      expect(find.byKey(const ValueKey('payment-qr')), findsNothing);
      expect(find.text('Payment Successful!'), findsNothing);
    });

    testWidgets(
      'a checkout return fetches existing payment rather than creating one',
      (tester) async {
        final payments = _FakePayments();
        await tester.pumpWidget(
          MaterialApp(
            home: PaymentMethodScreen(paymentId: 'existing', service: payments),
          ),
        );
        await _settleFonts(tester);
        expect(payments.created, 0);
        expect(find.text('Payment Successful!'), findsNothing);
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('check-status')),
          120,
        );
        expect(find.byKey(const ValueKey('check-status')), findsOneWidget);
      },
    );
    testWidgets('cancelling checkout never shows successful payment', (
      tester,
    ) async {
      final payments = _FakePayments();
      await _pumpPayment(tester, payments);
      await _tap(tester, find.byKey(const ValueKey('cancel-checkout')));
      await _tap(
        tester,
        find.widgetWithText(TextButton, 'Cancel checkout').last,
      );
      expect(find.text('Checkout cancelled'), findsOneWidget);
      expect(find.text('Payment Successful!'), findsNothing);
      expect(find.byKey(const ValueKey('open-checkout')), findsNothing);
    });

    testWidgets('an expired checkout is reported when checking status', (
      tester,
    ) async {
      await _pumpPayment(
        tester,
        _FakePayments(statusOnCheck: PaymentStatus.expired),
      );

      await tester.pump(const Duration(seconds: 3));
      await _settleFonts(tester);
      expect(find.text('Checkout expired'), findsOneWidget);
      expect(find.byKey(const ValueKey('open-checkout')), findsNothing);
    });

    testWidgets('a non-organizer sees the database reason', (tester) async {
      await _pumpPayment(
        tester,
        _FakePayments(
          createError: const PostgrestException(
            message:
                'Only group organizers can buy a plan. Create a group first.',
            code: '42501',
            hint: 'payment_not_allowed:not_organizer',
          ),
        ),
      );

      expect(find.byKey(const ValueKey('payment-error')), findsOneWidget);
      expect(
        find.text(
          'Only group organizers can buy a plan. Create a group first.',
        ),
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
