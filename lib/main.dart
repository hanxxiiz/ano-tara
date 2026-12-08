import 'package:flutter/material.dart';

import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:anotara/services/auth_service.dart';

import 'app_routes.dart';
import 'core/theme/slide_page_route.dart';
import 'features/itinerary/data/tomtom_service.dart';
import 'features/trips/presentation/screens/trips_list_screen.dart';
import 'features/profile/presentation/screens/profile_screen.dart';
import 'features/profile/presentation/screens/subscription_screen.dart';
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

class AnoTaraApp extends StatelessWidget {
  const AnoTaraApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Ano Tara',
      theme: buildAppTheme(),
      home: const AuthGate(),
      // The four main tabs switch with no page transition.
      onGenerateRoute: (settings) {
        final WidgetBuilder? builder = switch (settings.name) {
          AppRoutes.home => (_) => const HomeScreen(),
          AppRoutes.trips => (_) => const TripsListScreen(),
          AppRoutes.groups => (_) => const GroupsListScreen(),
          AppRoutes.profile => (_) => const ProfileScreen(),
          _ => null,
        };
        if (builder == null) return null;
        return InstantPageRoute<void>(settings: settings, builder: builder);
      },
      routes: {
        AppRoutes.createTrip: (_) =>
            const GroupsListScreen(selectGroupForTrip: true),
        AppRoutes.onboarding: (_) => const OnboardingFlow(),
        AppRoutes.editPreferences: (_) => const OnboardingFlow(editing: true),
        AppRoutes.notifications: (_) => const NotificationsScreen(),
        AppRoutes.subscription: (_) => const SubscriptionScreen(),
        AppRoutes.settings: (_) => const SettingsScreen(),
        AppRoutes.personalInformation: (_) =>
            const PersonalInformationScreen(),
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
