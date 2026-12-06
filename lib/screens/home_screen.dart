import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../app_routes.dart';
import '../theme/app_theme.dart';
import '../services/home_repository.dart';
import '../widgets/home_section.dart';
import '../widgets/hero_banner_trio.dart';
import '../components/atoms/app_button.dart';
import '../components/organisms/app_main_top_bar.dart';
import '../components/organisms/app_bottom_navigation.dart';
import '../components/organisms/trip_summary_card.dart';
import '../components/molecules/group_tile.dart';
import '../components/molecules/action_needed_tile.dart';
import '../core/theme/smooth_page_route.dart';
import '../models/group_models.dart';
import '../../features/groups/presentation/widgets/data/group_repository.dart';
import '../../features/groups/presentation/widgets/data/group_mappers.dart';
import '../features/trips/presentation/screens/trip_overview_screen.dart';
import '../../components/atoms/app_avatar.dart';
import 'groups/group_details_screen.dart';
import 'groups/groups_list_screen.dart';
import 'home_quick_actions_screens.dart';
import 'notifications_screen.dart';
import '../components/molecules/floating_messages_button.dart';

/// Dashboard for group travel planning.
class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    this.repository = const HomeRepository(),
    this.showActionPreviews = true,
    this.groupRepository,
  });

  final HomeRepository repository;
  final bool showActionPreviews;
  final GroupRepository? groupRepository;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final PageController _tripsPageController = PageController();
  int _currentTripIndex = 0;

  late Future<List<GroupSummary>> _groups;
  late Future<List<HomeTrip>> _trips;
  late Future<HomeActions> _actions;

  @override
  void initState() {
    super.initState();
    _loadSections();
    GroupRepository.changes.addListener(_onGroupsChanged);
  }

  void _onGroupsChanged() {
    if (mounted) setState(_loadSections);
  }

  Future<List<GroupSummary>> _loadGroupSummaries() async {
    final rows = await (widget.groupRepository ?? GroupRepository())
        .myGroupsDetailed();
    return [for (final row in rows) groupSummaryFromRow(row)];
  }

  void _loadSections() {
    _groups = _loadGroupSummaries();
    _trips = widget.repository.loadUpcomingTrips();
    _actions = widget.repository.loadActions();
  }

  Future<void> _refresh() async {
    setState(_loadSections);
    // Each section's FutureBuilder presents its own failure.
    await Future.wait<void>([
      _groups.then<void>((_) {}, onError: (Object _) {}),
      _trips.then<void>((_) {}, onError: (Object _) {}),
      _actions.then<void>((_) {}, onError: (Object _) {}),
    ]);
  }

  @override
  void dispose() {
    GroupRepository.changes.removeListener(_onGroupsChanged);
    _tripsPageController.dispose();
    super.dispose();
  }

  /// Personalized greeting name from Supabase user session or default.
  String get _greetingName {
    try {
      final user = Supabase.instance.client.auth.currentUser;
      final name =
          user?.userMetadata?['username'] ??
          user?.userMetadata?['first_name'] ??
          user?.email?.split('@').first;
      if (name != null && name.toString().trim().isNotEmpty) {
        return name.toString().trim();
      }
    } catch (_) {
      // Supabase uninitialized or offline fallback
    }
    return 'blackxswann';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.primaryBackground,

      // =======================================================================
      // A. TOPBAR
      // =======================================================================
      appBar: AppMainTopBar(
        onNotificationTap: () =>
            Navigator.of(context).pushNamed(AppRoutes.notifications),
      ),
      // =======================================================================
      // MAIN SCROLLABLE CONTENT (Sections B through F)
      // =======================================================================
      body: SafeArea(
        top: false,
        child: RefreshIndicator(
          onRefresh: _refresh,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(
              horizontal: AppTokens.pagePaddingHorizontal,
              vertical: 12,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // ---------------------------------------------------------------
                // B. GREETING SECTION
                // ---------------------------------------------------------------
                Text(
                  'Good day, $_greetingName!',
                  style: const TextStyle(
                    fontFamily: AppFonts.urbanist,
                    color: AppColors.primaryText,
                    fontSize: 21,
                    fontWeight: FontWeight.bold,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(height: 16),

                // ---------------------------------------------------------------
                // C. PROMOTIONAL BANNER
                // ---------------------------------------------------------------
                Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: AppColors.promotionalBanner,
                    borderRadius: BorderRadius.circular(AppTokens.cardRadius),
                    border: Border.all(
                      color: AppColors.primaryDarkAccent,
                      width: AppTokens.borderWidth,
                    ),
                    boxShadow: AppTokens.hardShadow,
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Stack(
                    children: [
                      // Illustration of friends positioned on the right
                      const Positioned(
                        right: -2,
                        bottom: 0,
                        child: HeroBannerTrio(width: 155, height: 180),
                      ),
                      // Banner Text and CTA Button on the left
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              "Tara? Let's\nmake it happen",
                              style: TextStyle(
                                fontFamily: AppFonts.urbanist,
                                color: Color(0xFF0F0331),
                                fontSize: 22,
                                fontWeight:
                                    FontWeight.w800, // Urbanist ExtraBold
                                height: 1.15,
                                letterSpacing: -0.4,
                              ),
                            ),
                            const SizedBox(height: 8),
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 175),
                              child: const Text(
                                "Get the group together and start planning what's next.",
                                style: TextStyle(
                                  fontFamily: AppFonts.openSans,
                                  color: Color(0xFF0F0331),
                                  fontSize: 11.5,
                                  fontWeight:
                                      FontWeight.normal, // Open Sans Regular
                                  height: 1.35,
                                ),
                              ),
                            ),
                            const SizedBox(height: 14),
                            AppButton(
                              isFullWidth: false,
                              size: AppButtonSize.small,
                              text: 'Plan a Trip',
                              onPressed: () => Navigator.of(
                                context,
                              ).pushNamed(AppRoutes.createTrip),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppTokens.sectionSpacing),

                // ---------------------------------------------------------------
                // D. GROUPS SECTION
                // ---------------------------------------------------------------
                _buildSectionHeading('Groups'),
                const SizedBox(height: 12),
                HomeSection<List<GroupSummary>>(
                  title: 'Groups',
                  future: _groups,
                  onRetry: () => setState(() {
                    _groups = _loadGroupSummaries()..ignore();
                  }),
                  skeleton: const _GroupsSkeleton(),
                  empty: const HomeSectionStatus(
                    icon: Iconsax.people5,
                    title: 'No groups yet',
                    description:
                        'Great adventures start with good company. Create or join a group to get started.',
                  ),
                  buildContent: (groups) =>
                      groups.isEmpty ? null : _buildGroups(groups),
                ),
                const SizedBox(height: AppTokens.sectionSpacing),
                _buildSectionHeading('Upcoming Trips'),
                const SizedBox(height: 12),
                HomeSection<List<HomeTrip>>(
                  title: 'Upcoming Trips',
                  future: _trips,
                  onRetry: () => setState(() {
                    _trips = widget.repository.loadUpcomingTrips()..ignore();
                  }),
                  skeleton: const _TripsSkeleton(),
                  empty: const HomeSectionStatus(
                    icon: Iconsax.calendar5,
                    title: 'No upcoming trips',
                    description:
                        'Your next adventure awaits! Start planning a trip with your group.',
                  ),
                  buildContent: (trips) =>
                      trips.isEmpty ? null : _buildTrips(trips),
                ),
                const SizedBox(height: AppTokens.sectionSpacing),
                _buildSectionHeading('Action Needed'),
                const SizedBox(height: 12),
                HomeSection<HomeActions>(
                  title: 'Action Needed',
                  future: _actions,
                  onRetry: () => setState(() {
                    _actions = widget.repository.loadActions()..ignore();
                  }),
                  skeleton: const _ActionsSkeleton(),
                  empty: const HomeSectionStatus(
                    icon: Iconsax.tick_circle,
                    title: "You're all caught up!",
                    description:
                        'There are no pending actions that need your attention right now.',
                  ),
                  buildContent: _buildActions,
                  errorContent: widget.showActionPreviews
                      ? _buildActions((
                          invitations: 0,
                          hasUnsettledExpenses: false,
                          rsvps: 0,
                        ))
                      : null,
                ),
                const SizedBox(height: 24),
              ],
            ),
          ),
        ),
      ),

      // =======================================================================
      // FLOATING MESSAGES BUTTON
      // =======================================================================
      floatingActionButton: const FloatingMessagesButton(),

      // =======================================================================
      // G. BOTTOM NAVBAR
      // =======================================================================
      bottomNavigationBar: AppBottomNavigation(
        currentIndex: 0,
        onCreateTrip: _pickTripGroup,
      ),
    );
  }

  Widget _buildGroups(List<GroupSummary> groups) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      physics: const BouncingScrollPhysics(),
      child: Row(
        spacing: 12,
        children: [
          for (final group in groups)
            GroupTile(
              name: group.name,
              avatarUrl: group.avatarUrl,
              onTap: () => _openGroupSummary(group),
            ),
        ],
      ),
    );
  }

  Future<void> _openGroupSummary(GroupSummary group) async {
    try {
      final repo = widget.groupRepository ?? GroupRepository();
      final details = groupDetailsFrom(await repo.loadGroup(group.id));
      if (!mounted) return;
      await Navigator.of(
        context,
      ).push(SmoothPageRoute(page: GroupDetailsScreen(group: details)));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Couldn\'t open that group.')),
        );
    }
  }

  /// The plus icon: choose a real group, then plan a trip for it.
  void _pickTripGroup() {
    Navigator.of(context).push(
      SmoothPageRoute(page: const GroupsListScreen(selectGroupForTrip: true)),
    );
  }

  Widget _buildTrips(List<HomeTrip> trips) {
    final activeIndex = _currentTripIndex.clamp(0, trips.length - 1);
    return Column(
      children: [
        SizedBox(
          height: 256,
          child: PageView.builder(
            controller: _tripsPageController,
            itemCount: trips.length,
            onPageChanged: (index) => setState(() => _currentTripIndex = index),
            itemBuilder: (context, index) {
              final trip = trips[index];
              final dateFormat = MaterialLocalizations.of(context);
              final dates = [
                if (trip.startsAt case final start?)
                  dateFormat.formatShortMonthDay(start.toLocal()),
                if (trip.endsAt case final end?)
                  dateFormat.formatShortMonthDay(end.toLocal()),
              ];
              return Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Align(
                  alignment: Alignment.topCenter,
                  child: TripSummaryCard(
                    title: trip.name,
                    location: trip.destination,
                    groupLabel: trip.goingCount > 0
                        ? '${trip.groupName} (${trip.goingCount} going)'
                        : trip.groupName,
                    dateRange: dates.join(' - '),
                    imageUrl: '',
                    onTap: () => _openTripOverview(trip),
                  ),
                ),
              );
            },
          ),
        ),
        if (trips.length > 1) ...[
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: List.generate(trips.length, (index) {
                return AnimatedContainer(
                  duration: const Duration(milliseconds: 250),
                  margin: const EdgeInsets.symmetric(horizontal: 4),
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: activeIndex == index
                        ? AppColors.promotionalBanner
                        : AppColors.primaryBackground,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: AppColors.primaryDarkAccent,
                      width: 1.5,
                    ),
                  ),
                );
              }),
            ),
          ),
        ],
      ],
    );
  }

  Widget? _buildActions(HomeActions actions) {
    final tiles = [
      if (actions.invitations > 0 || widget.showActionPreviews)
        ActionNeededTile(
          title: 'Pending Invitations',
          description: actions.invitations == 0
              ? 'View sample invitations.'
              : actions.invitations == 1
              ? 'One invitation is waiting for your response.'
              : '${actions.invitations} invitations are waiting for your response.',
          badgeColor: AppColors.primaryBlue,
          icon: Iconsax.sms_star5,
          onTap: () =>
              _openAction(const NotificationsScreen(initialTabIndex: 1)),
        ),
      if (actions.hasUnsettledExpenses || widget.showActionPreviews)
        ActionNeededTile(
          title: 'Unsettled Expenses',
          description: 'View outstanding trip balances.',
          badgeColor: AppColors.promotionalBanner,
          icon: Iconsax.bitcoin_convert5,
          onTap: () => _openAction(const UnsettledExpensesScreen()),
        ),
      if (actions.rsvps > 0 || widget.showActionPreviews)
        ActionNeededTile(
          title: 'Pending Responses',
          description: 'See who hasn’t replied to trip invitations.',
          badgeColor: AppColors.secondaryYellow,
          icon: Iconsax.sms_star5,
          onTap: () => _openAction(const PendingResponsesScreen()),
        ),
    ];
    return tiles.isEmpty ? null : Column(spacing: 12, children: tiles);
  }

  Widget _buildSectionHeading(String title) {
    return Text(
      title,
      style: const TextStyle(
        fontFamily: AppFonts.urbanist,
        color: AppColors.primaryText,
        fontSize: 18,
        fontWeight: FontWeight.bold,
        letterSpacing: -0.2,
      ),
    );
  }

  /// Opens the group's details; [tripId] puts that trip first in Trips.
  void _onGroupTap(String groupName, {String? tripId}) {
    Navigator.of(context).push(
      SmoothPageRoute(
        page: GroupDetailsScreen(
          group: GroupDetails.sample(groupName),
          focusedTripId: tripId,
        ),
      ),
    );
  }

  void _openAction(Widget page) =>
      Navigator.of(context).push(SmoothPageRoute<void>(page: page));

  void _openTripOverview(HomeTrip trip) {
    Navigator.of(
      context,
    ).push(SmoothPageRoute<void>(page: TripOverviewScreen(tripId: trip.id)));
  }
}

class _GroupsSkeleton extends StatelessWidget {
  const _GroupsSkeleton();

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      physics: const NeverScrollableScrollPhysics(),
      child: Row(
        spacing: 12,
        children: List.generate(
          4,
          (_) => const Column(
            children: [
              HomeSkeletonBlock(width: 90, height: 90, radius: 16),
              SizedBox(height: 10),
              HomeSkeletonBlock(width: 56, height: 14),
            ],
          ),
        ),
      ),
    );
  }
}

class _ActionsSkeleton extends StatelessWidget {
  const _ActionsSkeleton();

  @override
  Widget build(BuildContext context) {
    return Column(
      spacing: 12,
      children: List.generate(
        3,
        (_) => const Padding(
          padding: EdgeInsets.all(12),
          child: Row(
            spacing: 12,
            children: [
              HomeSkeletonBlock(width: 72, height: 72),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 8,
                  children: [
                    HomeSkeletonBlock(width: 140, height: 15),
                    HomeSkeletonBlock(width: double.infinity, height: 12),
                    HomeSkeletonBlock(width: 100, height: 12),
                  ],
                ),
              ),
              HomeSkeletonBlock(width: 16, height: 16),
            ],
          ),
        ),
      ),
    );
  }
}

class _TripsSkeleton extends StatelessWidget {
  const _TripsSkeleton();

  @override
  Widget build(BuildContext context) {
    return const SizedBox(
      height: 326,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          HomeSkeletonBlock(width: double.infinity, height: 125, radius: 16),
          Padding(
            padding: EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 12,
              children: [
                HomeSkeletonBlock(width: 160, height: 18),
                HomeSkeletonBlock(width: 130, height: 14),
                HomeSkeletonBlock(width: 100, height: 14),
                HomeSkeletonBlock(width: 110, height: 14),
              ],
            ),
          ),
          Spacer(),
          Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 8,
              children: [
                HomeSkeletonBlock(width: 8, height: 8),
                HomeSkeletonBlock(width: 8, height: 8),
                HomeSkeletonBlock(width: 8, height: 8),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
