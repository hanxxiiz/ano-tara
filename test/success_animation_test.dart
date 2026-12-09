import 'dart:convert';
import 'dart:ui' as ui;

import 'package:anotara/components/molecules/success_animation.dart';
import 'package:anotara/features/itinerary/presentation/screens/entry_added_screen.dart';
import 'package:anotara/features/subscription/presentation/screens/payment_success_screen.dart';
import 'package:anotara/features/trips/data/trip_repository.dart';
import 'package:anotara/models/notification_models.dart';
import 'package:anotara/models/subscription_plan.dart';
import 'package:anotara/screens/invitation_result_screen.dart';
import 'package:anotara/screens/groups/group_sheets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('jeepney animation progresses and settles', (tester) async {
    const key = ValueKey('animation-boundary');
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: RepaintBoundary(key: key, child: SuccessAnimation()),
          ),
        ),
      ),
    );

    Future<String> frame() async {
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(key),
      );
      return (await tester.runAsync(() async {
        final image = await boundary.toImage();
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        return base64Encode(bytes!.buffer.asUint8List());
      }))!;
    }

    final start = await frame();
    await tester.pump(const Duration(milliseconds: 1500));
    final middle = await frame();
    await tester.pump(const Duration(milliseconds: 1600));
    final end = await frame();
    expect(middle, isNot(start));
    expect(end, isNot(middle));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('success screens fit and show the animation on a small phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const item = ItineraryItemModel(
      id: '1',
      category: 'activity',
      placeName: 'Trail',
      location: 'Cebu',
      title: 'Hiking',
      startTime: '09:00',
      endTime: '10:00',
    );
    for (final screen in <Widget>[
      PaymentSuccessScreen(plan: SubscriptionPlan.fallbackCatalog.last),
      const EntryAddedScreen(item: item),
      const InvitationResultScreen(
        invitationType: InvitationType.group,
        accepted: true,
        targetName: 'Group',
      ),
    ]) {
      await tester.pumpWidget(MaterialApp(home: screen));
      await tester.pumpAndSettle();
      expect(find.byType(SuccessAnimation), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(
      const MaterialApp(
        home: InvitationResultScreen(
          invitationType: InvitationType.group,
          accepted: false,
          targetName: 'Group',
        ),
      ),
    );
    expect(find.byType(SuccessAnimation), findsNothing);
  });

  testWidgets('reduced motion immediately shows the completed illustration', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: Scaffold(body: SuccessAnimation()),
        ),
      ),
    );
    expect(tester.binding.transientCallbackCount, 0);
    expect(find.bySemanticsLabel('Success'), findsOneWidget);
  });

  testWidgets('join success sheet shows animation and keeps its actions', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showJoinSuccessSheet(context, groupName: 'Crew'),
              child: const Text('Show'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Show'));
    await tester.pumpAndSettle();
    expect(find.byType(SuccessAnimation), findsOneWidget);
    expect(find.text('Successfully Joined!'), findsOneWidget);
    expect(find.text('View Group'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
