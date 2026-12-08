import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:anotara/app_routes.dart';
import 'package:anotara/components/atoms/app_icon.dart';
import 'package:anotara/components/organisms/floating_messaging_layout.dart';
import 'package:anotara/components/organisms/messages_shortcut_sheet.dart';
import 'package:anotara/components/molecules/app_chat_message.dart';
import 'package:anotara/components/molecules/app_message_composer.dart';
import 'package:anotara/components/molecules/floating_messages_button.dart';
import 'package:anotara/components/molecules/message_thread_tile.dart';
import 'package:anotara/core/constants/app_colors.dart';
import 'package:anotara/features/group_chat/presentation/screens/group_chat_screen.dart';
import 'package:anotara/features/group_chat/presentation/screens/messages_list_screen.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  testWidgets('MessagesListScreen shows loading, threads, search & empty state',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: MessagesListScreen(
          initialLoadingDuration: Duration(milliseconds: 200),
        ),
      ),
    );

    // Loading state shown initially
    expect(find.byType(MessageThreadTileSkeleton), findsWidgets);

    // Finish loading
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();

    expect(find.text('Messages'), findsOneWidget);
    expect(find.text('Hannah Dul Set'), findsOneWidget);
    expect(find.text('Wala ko kabalo asa ta oy'), findsOneWidget);

    // Search group filters results
    await tester.enterText(find.byType(TextField), 'Hannah');
    await tester.pump();
    expect(find.text('Hannah Dul Set'), findsOneWidget);
    expect(find.text('Eco Warriors'), findsNothing);

    // Non-matching search shows empty state
    await tester.enterText(find.byType(TextField), 'Nonexistent Group XYZ');
    await tester.pump();
    expect(find.text('No groups found'), findsOneWidget);
    expect(find.text('Clear search'), findsOneWidget);
  });

  testWidgets(
      'GroupChatScreen shows loading, distinct sent/received bubbles, and sends messages',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: GroupChatScreen(
          threadId: 'group_2',
          initialLoadingDuration: Duration(milliseconds: 200),
        ),
      ),
    );

    // Loading state
    expect(find.text('Hannah Dul Set'), findsOneWidget);

    // Wait for messages to load
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();

    expect(find.byType(AppChatMessage), findsWidgets);

    // Verify sent and received bubbles use distinct alignments and colors
    final receivedFinder = find.byWidgetPredicate(
      (w) => w is AppChatMessage && !w.isMe,
    );
    final sentFinder = find.byWidgetPredicate(
      (w) => w is AppChatMessage && w.isMe,
    );
    expect(receivedFinder, findsWidgets);
    expect(sentFinder, findsWidgets);

    final receivedContainer = tester.widgetList<Container>(
      find.descendant(
        of: receivedFinder.first,
        matching: find.byType(Container),
      ),
    );
    final sentContainer = tester.widgetList<Container>(
      find.descendant(
        of: sentFinder.first,
        matching: find.byType(Container),
      ),
    );

    final hasLightReceivedBubble = receivedContainer.any((c) {
      final dec = c.decoration;
      return dec is BoxDecoration && dec.color == AppColors.secondaryLight;
    });
    final hasNavySentBubble = sentContainer.any((c) {
      final dec = c.decoration;
      return dec is BoxDecoration && dec.color == AppColors.primaryNavy;
    });

    expect(hasLightReceivedBubble, isTrue);
    expect(hasNavySentBubble, isTrue);

    // Send a new message
    await tester.enterText(find.byType(TextField), 'Tara Colon!');
    await tester.tap(find.byTooltip('Send message'));
    await tester.pumpAndSettle();

    expect(find.text('Tara Colon!'), findsOneWidget);
  });

  testWidgets(
      'AppChatMessage hides current user avatar and aligns received avatar with last bubble',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppChatMessage(
                  text: 'First from Hannah',
                  isMe: false,
                  senderName: 'Hannah',
                  showSenderName: true,
                  showAvatar: false,
                  isFirstInGroup: true,
                  isLastInGroup: false,
                ),
                AppChatMessage(
                  text: 'Second from Hannah\nwith a second line',
                  isMe: false,
                  senderName: 'Hannah',
                  showSenderName: false,
                  showAvatar: true,
                  isFirstInGroup: false,
                  isLastInGroup: true,
                ),
                AppChatMessage(
                  text: 'Reply from me',
                  isMe: true,
                  showAvatar: true,
                  isFirstInGroup: true,
                  isLastInGroup: true,
                ),
              ],
            ),
          ),
        ),
      ),
    );

    final firstMsg = find.byWidgetPredicate(
      (w) => w is AppChatMessage && w.text == 'First from Hannah',
    );
    final lastMsg = find.byWidgetPredicate(
      (w) => w is AppChatMessage && w.text.startsWith('Second from Hannah'),
    );
    final sentMsg = find.byWidgetPredicate(
      (w) => w is AppChatMessage && w.isMe,
    );

    // Sender name only on the first message of the run
    expect(find.descendant(of: firstMsg, matching: find.text('Hannah')),
        findsOneWidget);
    expect(find.descendant(of: lastMsg, matching: find.text('Hannah')),
        findsNothing);

    // Avatar only on the last received message, and never on sent messages
    expect(find.descendant(of: firstMsg, matching: find.byType(AppIcon)),
        findsNothing);
    expect(find.descendant(of: lastMsg, matching: find.byType(AppIcon)),
        findsOneWidget);
    expect(find.descendant(of: sentMsg, matching: find.byType(AppIcon)),
        findsNothing);

    // First and last received bubbles align on the same left x-coordinate
    final firstBubbleContainer = find.descendant(
      of: firstMsg,
      matching: find.byWidgetPredicate(
        (w) =>
            w is Container &&
            w.decoration is BoxDecoration &&
            (w.decoration as BoxDecoration).color == AppColors.secondaryLight,
      ),
    );
    final lastBubbleContainer = find.descendant(
      of: lastMsg,
      matching: find.byWidgetPredicate(
        (w) =>
            w is Container &&
            w.decoration is BoxDecoration &&
            (w.decoration as BoxDecoration).color == AppColors.secondaryLight,
      ),
    );
    final avatarContainer = find.descendant(
      of: lastMsg,
      matching: find.byWidgetPredicate(
        (w) =>
            w is Container &&
            w.decoration is BoxDecoration &&
            (w.decoration as BoxDecoration).shape == BoxShape.circle,
      ),
    );

    final firstBubbleRect = tester.getRect(firstBubbleContainer);
    final lastBubbleRect = tester.getRect(lastBubbleContainer);
    final avatarRect = tester.getRect(avatarContainer);

    expect(firstBubbleRect.left, closeTo(lastBubbleRect.left, 0.5));
    // Profile icon bottom-aligns with the last message bubble
    expect(avatarRect.bottom, closeTo(lastBubbleRect.bottom, 0.5));
  });

  testWidgets(
      'GroupChatScreen auto-scrolls to latest sent message above the input field',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: GroupChatScreen(
          threadId: 'group_2',
          initialLoadingDuration: Duration.zero,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Scroll up away from the latest message
    final listFinder = find.byType(ListView);
    await tester.drag(listFinder, const Offset(0, 300));
    await tester.pumpAndSettle();

    // Send a new message
    const sentText = 'Latest message stays visible!';
    await tester.enterText(find.byType(TextField), sentText);
    await tester.tap(find.byTooltip('Send message'));
    await tester.pumpAndSettle();

    final latestMsgFinder = find.text(sentText);
    expect(latestMsgFinder, findsOneWidget);

    // Ensure the latest message is fully visible above the message composer
    final latestMsgRect = tester.getRect(latestMsgFinder);
    final composerRect = tester.getRect(find.byType(AppMessageComposer));
    expect(latestMsgRect.bottom, lessThan(composerRect.top));
  });

  testWidgets('GroupChatScreen shows empty state for a group with no messages',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: GroupChatScreen(
          threadId: 'group_1',
          initialLoadingDuration: Duration.zero,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('No messages yet'), findsOneWidget);
    expect(find.text('Say hello'), findsNothing);
    expect(find.byType(AppMessageComposer), findsOneWidget);
  });

  testWidgets('Consecutive bubbles connect along the sender edge', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              for (final isMe in [true, false])
                for (final (first, last) in [
                  (true, false),
                  (false, false),
                  (false, true),
                  (true, true),
                ])
                  AppChatMessage(
                    key: ValueKey((isMe, first, last)),
                    text: 'Message',
                    isMe: isMe,
                    showAvatar: false,
                    isFirstInGroup: first,
                    isLastInGroup: last,
                  ),
            ],
          ),
        ),
      ),
    );

    const rounded = Radius.circular(16);
    const connected = Radius.circular(6);
    for (final isMe in [true, false]) {
      for (final (first, last) in [
        (true, false),
        (false, false),
        (false, true),
        (true, true),
      ]) {
        final bubble = find.byKey(ValueKey((isMe, first, last)));
        final container = tester.widget<Container>(
          find.descendant(of: bubble, matching: find.byType(Container)),
        );
        final decoration = container.decoration! as BoxDecoration;
        final corners = decoration.borderRadius! as BorderRadius;
        expect(
          isMe ? corners.topRight : corners.topLeft,
          first ? rounded : connected,
        );
        expect(
          isMe ? corners.bottomRight : corners.bottomLeft,
          last ? rounded : connected,
        );
        expect(isMe ? corners.topLeft : corners.topRight, rounded);
        expect(isMe ? corners.bottomLeft : corners.bottomRight, rounded);
      }
    }
  });

  testWidgets('Messaging stays anchored across tabs and panel transitions', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 540));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final navigator = GlobalKey<NavigatorState>();
    final observer = MessagingRouteObserver();
    var pageTaps = 0;
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        navigatorObservers: [observer],
        initialRoute: AppRoutes.home,
        routes: {
          for (final route in [
            AppRoutes.home,
            AppRoutes.trips,
            AppRoutes.groups,
            AppRoutes.profile,
            AppRoutes.settings,
          ])
            route: (_) => Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: TextButton(
                  onPressed: () => pageTaps++,
                  child: const Text('Page action'),
                ),
              ),
            ),
        },
        builder: (context, child) => ValueListenableBuilder(
          valueListenable: observer.topRoute,
          builder: (context, route, _) => FloatingMessagingLayout(
            visible: isMessagingTab(route),
            navigatorKey: navigator,
            child: child!,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final button = find.byType(FloatingMessagesButton);
    final panel = find.byType(MessagesShortcutPanel);
    final anchor = tester.getRect(button);
    final buttonElement = tester.element(button);

    for (final route in [
      AppRoutes.trips,
      AppRoutes.groups,
      AppRoutes.profile,
    ]) {
      navigator.currentState!.pushNamed(route);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expect(tester.getRect(button), anchor);
      expect(tester.element(button), same(buttonElement));
      await tester.pumpAndSettle();
    }

    await tester.tap(button);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.getRect(button), anchor);
    await tester.pump(const Duration(milliseconds: 180));
    final loadingRect = tester.getRect(panel);
    await tester.pumpAndSettle();

    final panelRect = tester.getRect(panel);
    expect(panelRect, loadingRect);
    expect(panelRect.bottom, closeTo(anchor.top - 8, .01));
    expect(panelRect.right, anchor.right);
    expect(panelRect.left, greaterThanOrEqualTo(16));
    expect(panelRect.top, greaterThanOrEqualTo(16));
    final panelElement = tester.element(panel);
    final search = find.descendant(of: panel, matching: find.byType(TextField));
    await tester.enterText(search, 'Sample search');
    await tester.pump();
    await tester.tap(find.byTooltip('Expand Messages panel'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 140));
    final growingHeight = tester.getSize(panel).height;
    expect(growingHeight, greaterThan(panelRect.height));
    await tester.pumpAndSettle();

    final expandedRect = tester.getRect(panel);
    expect(expandedRect.height, greaterThan(growingHeight));
    expect(expandedRect.bottom, panelRect.bottom);
    expect(expandedRect.top, greaterThanOrEqualTo(16));
    expect(tester.element(panel), same(panelElement));
    expect(tester.widget<TextField>(search).controller!.text, 'Sample search');
    expect(tester.getRect(button), anchor);

    await tester.tap(find.byTooltip('Collapse Messages panel'));
    await tester.pumpAndSettle();
    expect(tester.getRect(panel), panelRect);
    expect(tester.element(panel), same(panelElement));

    await tester.tap(find.byTooltip('Close'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(panel, findsOneWidget);
    expect(tester.getRect(button), anchor);
    await tester.pumpAndSettle();
    expect(panel, findsNothing);

    await tester.tap(button);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Page action'));
    await tester.pumpAndSettle();
    expect(pageTaps, 1);
    expect(panel, findsNothing);

    navigator.currentState!.pushNamed(AppRoutes.settings);
    await tester.pumpAndSettle();
    expect(button, findsNothing);
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(tester.getRect(button), anchor);
  });
}
