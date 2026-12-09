import 'dart:async';
import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';
import 'services/checkout_return.dart';
import 'features/subscription/presentation/screens/payment_method_screen.dart';
import 'package:flutter/material.dart';

import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:anotara/services/auth_service.dart';

import 'app_routes.dart';
import 'components/organisms/floating_messaging_layout.dart';
import 'core/theme/slide_page_route.dart';
import 'features/itinerary/data/tomtom_service.dart';
import 'features/trips/presentation/screens/trips_list_screen.dart';
import 'features/profile/presentation/screens/profile_screen.dart';
import 'features/profile/presentation/screens/subscription_screen.dart';
import 'features/schedule/presentation/screens/my_schedule_screen.dart';
import 'features/schedule/presentation/screens/trip_invites_screen.dart';
import 'features/group_chat/presentation/screens/messages_list_screen.dart';
import 'screens/groups/groups_list_screen.dart';
import 'screens/home_screen.dart';
import 'screens/notifications_screen.dart';
import 'screens/onboarding/onboarding_flow.dart';
import 'screens/settings/settings_screens.dart';
import 'screens/view_trip_members_screen.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await TomTomService.loadLocalConfiguration();

  await Supabase.initialize(
    url: 'https://mfeoezkjndigezqrcehh.supabase.co',
    publishableKey: 'sb_publishable_AkrMT6v0CFsSfENL1KUovQ_nCIifJ4y',
  );

  runApp(const AnoTaraApp());
}

final supabase = Supabase.instance.client;

class AnoTaraApp extends StatefulWidget {
  const AnoTaraApp({super.key});

  @override
  State<AnoTaraApp> createState() => _AnoTaraAppState();
}

class _AnoTaraAppState extends State<AnoTaraApp> {
  final _navigator = GlobalKey<NavigatorState>();
  final _messagingRoutes = MessagingRouteObserver();
  final _authGateShowsHome = ValueNotifier(false);
  StreamSubscription<Uri>? _links;
  StreamSubscription<AuthState>? _auth;
  String? _pendingReturn;
  @override
  void initState() {
    super.initState();
    _auth = supabase.auth.onAuthStateChange.listen((_) => _flushReturn());
    if (kIsWeb) {
      _receiveReturn(Uri.base);
    } else {
      try {
        final links = AppLinks();
        _links = links.uriLinkStream.listen(_receiveReturn, onError: (_) {});
        links
            .getInitialLink()
            .then((uri) {
              if (uri != null && mounted) _receiveReturn(uri);
            })
            .catchError((_) {});
      } catch (_) {
        /* Unsupported desktop or test platform. */
      }
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _flushReturn());
  }

  void _receiveReturn(Uri uri) {
    final id = checkoutReturnPaymentId(uri);
    if (id == null || !mounted) return;
    _pendingReturn = id;
    _flushReturn();
  }

  void _flushReturn() {
    if (!mounted ||
        _pendingReturn == null ||
        supabase.auth.currentSession == null) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          _pendingReturn == null ||
          _navigator.currentState == null ||
          supabase.auth.currentSession == null) {
        return;
      }
      final id = _pendingReturn!;
      _pendingReturn = null;
      _navigator.currentState!.pushAndRemoveUntil(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: '/payment-return'),
          builder: (_) => PaymentMethodScreen(paymentId: id),
        ),
        (route) => route.isFirst,
      );
    });
  }

  @override
  void dispose() {
    _links?.cancel();
    _auth?.cancel();
    _authGateShowsHome.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: _navigator,
      initialRoute: '/',
      debugShowCheckedModeBanner: false,
      title: 'Ano Tara',
      theme: buildAppTheme(),
      navigatorObservers: [_messagingRoutes],
      builder: (context, child) => ListenableBuilder(
        listenable: Listenable.merge([
          _messagingRoutes.topRoute,
          _authGateShowsHome,
        ]),
        child: child,
        builder: (context, child) {
          final route = _messagingRoutes.topRoute.value;
          return FloatingMessagingLayout(
            visible:
                isMessagingTab(route) ||
                (route == AppRoutes.welcome && _authGateShowsHome.value),
            navigatorKey: _navigator,
            child: child!,
          );
        },
      ),
      home: AuthGate(
        homeBuilder: (_) => _AuthHome(
          onVisibilityChanged: (visible) {
            if (mounted) _authGateShowsHome.value = visible;
          },
        ),
      ),
      // The four main tabs switch with no page transition.
      onGenerateRoute: (settings) {
        final WidgetBuilder? builder = switch (settings.name) {
          AppRoutes.home => (_) => const HomeScreen(),
          AppRoutes.trips => (_) => const TripsListScreen(),
          AppRoutes.groups => (_) => const GroupsListScreen(),
          AppRoutes.profile => (_) => const ProfileScreen(),
          _ => null,
        };
        if (builder != null) {
          return InstantPageRoute<void>(settings: settings, builder: builder);
        }
        final page = switch (settings.name) {
          AppRoutes.settings => const SettingsScreen(),
          AppRoutes.personalInformation => const PersonalInformationScreen(),
          AppRoutes.accountSecurity => const AccountSecurityScreen(),
          AppRoutes.changeEmail => const ChangeEmailScreen(),
          AppRoutes.changePassword => const ChangePasswordScreen(),
          AppRoutes.helpSupport => const HelpSupportScreen(),
          AppRoutes.subscription => const SubscriptionScreen(),
          _ => null,
        };
        return page == null
            ? null
            : SlidePageRoute<void>(
                page: page,
                settings: settings,
                slideRight: true,
              );
      },
      routes: {
        AppRoutes.createTrip: (_) =>
            const GroupsListScreen(selectGroupForTrip: true),
        AppRoutes.onboarding: (_) => const OnboardingFlow(),
        AppRoutes.editPreferences: (_) => const OnboardingFlow(editing: true),
        AppRoutes.notifications: (_) => const NotificationsScreen(),
        AppRoutes.subscription: (_) => const SubscriptionScreen(),
        AppRoutes.mySchedule: (_) => const MyScheduleScreen(),
        AppRoutes.tripInvites: (_) => const TripInvitesScreen(),
        AppRoutes.settings: (_) => const SettingsScreen(),
        AppRoutes.personalInformation: (_) => const PersonalInformationScreen(),
        AppRoutes.accountSecurity: (_) => const AccountSecurityScreen(),
        AppRoutes.changeEmail: (_) => const ChangeEmailScreen(),
        AppRoutes.changePassword: (_) => const ChangePasswordScreen(),
        AppRoutes.helpSupport: (_) => const HelpSupportScreen(),
        AppRoutes.messages: (_) => const MessagesListScreen(),
        AppRoutes.tripMembers: (_) => const ViewTripMembersScreen(),
      },
    );
  }
}

class _AuthHome extends StatefulWidget {
  const _AuthHome({required this.onVisibilityChanged});

  final ValueChanged<bool> onVisibilityChanged;

  @override
  State<_AuthHome> createState() => _AuthHomeState();
}

class _AuthHomeState extends State<_AuthHome> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onVisibilityChanged(true);
    });
  }

  @override
  void dispose() {
    final onVisibilityChanged = widget.onVisibilityChanged;
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => onVisibilityChanged(false),
    );
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const HomeScreen();
}
