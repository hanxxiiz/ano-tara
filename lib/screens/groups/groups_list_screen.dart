import 'package:flutter/material.dart';
import '../../components/molecules/app_empty_state.dart';
import 'package:anotara/components/molecules/app_toast.dart';
import 'package:iconsax/iconsax.dart';

import '../../app_routes.dart';
import '../../components/atoms/app_button.dart';
import '../../components/atoms/app_skeleton.dart';
import '../../components/molecules/app_search_filter_bar.dart';
import '../../components/organisms/app_bottom_navigation.dart';
import '../../components/organisms/app_main_top_bar.dart';
import '../../components/organisms/group_list_card.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/app_typography.dart';
import '../../core/theme/smooth_page_route.dart';
import '../../core/theme/slide_page_route.dart';
import '../../features/itinerary/presentation/screens/itinerary_screen.dart';
import '../../features/trips/presentation/screens/create_trip_screen.dart';
import '../../models/group_models.dart';
import 'create_group_screen.dart';
import 'group_details_screen.dart';
import 'group_sheets.dart';

/// 05.01 Groups list, opened from the Groups item in the bottom nav.
class GroupsListScreen extends StatefulWidget {
  const GroupsListScreen({
    super.key,
    this.selectGroupForTrip = false,
    this.initialGroups,
    this.initialDetails = const {},
  });

  final bool selectGroupForTrip;
  final List<GroupSummary>? initialGroups;
  final Map<String, GroupDetails> initialDetails;

  @override
  State<GroupsListScreen> createState() => _GroupsListScreenState();
}

class _GroupsListScreenState extends State<GroupsListScreen> {
  late final List<GroupSummary> _groups =
      widget.initialGroups?.toList() ?? GroupSummary.sampleList();

  /// Groups created or joined in this session, so their details survive
  /// reopening.
  late final Map<String, GroupDetails> _created = {...widget.initialDetails};
  GroupFilter _filter = const GroupFilter();
  String _query = '';

  /// True while a pull-to-refresh is running.
  bool _refreshing = false;

  /// Groups are still local sample data, so a refresh only redraws the list.
  /// Swap the delay for the Supabase fetch once groups are backed by it.
  Future<void> _refresh() async {
    setState(() => _refreshing = true);
    await Future<void>.delayed(const Duration(milliseconds: 600));
    if (mounted) setState(() => _refreshing = false);
  }

  void _showMessage(String message) {
    showAppToast(context, message);
  }

  Future<void> _openFilter() async {
    final filter = await showFilterGroupsSheet(context, current: _filter);
    if (!mounted || filter == null) return;
    setState(() => _filter = filter);
  }

  void _openGroup(GroupSummary group) {
    final details =
        _created[group.id] ?? GroupDetails.sample(group.name, role: group.role);
    if (widget.selectGroupForTrip) {
      _planTrip(details);
      return;
    }
    Navigator.of(
      context,
    ).push(SmoothPageRoute(page: GroupDetailsScreen(group: details)));
  }

  void _pickTripGroup() {
    Navigator.of(context).push(
      SmoothPageRoute(
        page: GroupsListScreen(
          selectGroupForTrip: true,
          initialGroups: _groups,
          initialDetails: _created,
        ),
      ),
    );
  }

  Future<void> _planTrip(GroupDetails group) async {
    final result = await Navigator.of(context).push<CreateTripResult>(
      SmoothPageRoute(page: CreateTripScreen(group: group)),
    );
    if (!mounted || result == null) return;
    final navigator = Navigator.of(context);
    navigator.pushReplacement(
      SmoothPageRoute(
        page: GroupDetailsScreen(
          group: group.withTrip(result.trip),
          focusedTripId: result.trip.id,
        ),
      ),
    );
    if (result.action == TripReadyAction.planItinerary) {
      final trip = result.trip;
      navigator.push(
        SmoothPageRoute(
          page: ItineraryScreen(
            tripId: trip.id,
            destination: trip.location,
            tripDays: trip.days,
          ),
        ),
      );
    }
  }

  Future<void> _createGroup() async {
    final group = await Navigator.of(
      context,
    ).push<GroupDetails>(SlideUpPageRoute(page: const CreateGroupScreen()));
    if (!mounted || group == null) return;
    final summary = GroupSummary.fromDetails(group);
    setState(() {
      _created[group.id] = group;
      _groups.add(summary);
    });
    _openGroup(summary);
  }

  /// Enter code → success or invalid. Try Again on an invalid code reopens
  /// the code sheet; the joined group is added to the list.
  Future<void> _joinWithCode() async {
    while (true) {
      final code = await showJoinGroupSheet(context);
      if (!mounted || code == null) return;

      final match = GroupDetails.findByInviteCode(code);
      if (match == null) {
        final tryAgain = await showInvalidCodeSheet(context);
        if (!mounted || !tryAgain) return;
        continue;
      }

      final group = match.group;
      var summary = _groups.where((g) => g.id == group.id).firstOrNull;
      if (summary == null) {
        summary = GroupSummary.fromDetails(
          group,
          organizerName: match.organizerName,
        );
        setState(() {
          _created[group.id] = group;
          _groups.add(summary!);
        });
      }

      final viewGroup = await showJoinSuccessSheet(
        context,
        groupName: group.name,
      );
      if (!mounted || !viewGroup) return;
      _openGroup(summary);
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    final groups = _filter.apply(_groups, query: _query);

    return Scaffold(
      backgroundColor: AppColors.white,
      appBar: widget.selectGroupForTrip
          ? AppBar(
              backgroundColor: AppColors.white,
              elevation: 0,
              scrolledUnderElevation: 0,
              titleSpacing: 0,
              iconTheme: const IconThemeData(color: AppColors.secondaryDark),
              shape: const Border(
                bottom: BorderSide(
                  color: AppTypography.topBarDividerColor,
                  width: AppTypography.topBarDividerThickness,
                ),
              ),
              title: const Text(
                'Choose a group',
                style: AppTypography.topBarTitle,
              ),
            )
          : AppMainTopBar(
              onNotificationTap: () =>
                  Navigator.of(context).pushNamed(AppRoutes.notifications),
            ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        color: AppColors.primaryNavy,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 96),
          children: [
            AppSearchFilterBar(
              hintText: 'Search groups...',
              onChanged: (value) => setState(() => _query = value),
              onFilterTap: _openFilter,
            ),
            const SizedBox(height: 16),
            if (!widget.selectGroupForTrip)
              Row(
                children: [
                  Expanded(
                    child: AppButton(
                      text: 'Create Group',
                      borderRadius: 16,
                      customHeight: 50,
                      iconLeading: const Icon(
                        Iconsax.people,
                        size: 18,
                        color: AppColors.white,
                      ),
                      onPressed: _createGroup,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: AppButton(
                      text: 'Join with Code',
                      variant: AppButtonVariant.secondary,
                      borderRadius: 16,
                      customHeight: 50,
                      iconLeading: const Icon(
                        Iconsax.key,
                        size: 18,
                        color: AppColors.secondaryDark,
                      ),
                      onPressed: _joinWithCode,
                    ),
                  ),
                ],
              ),
            const SizedBox(height: 22),
            if (_refreshing)
              AppSkeleton(
                label: 'Loading groups',
                child: Column(
                  spacing: 16,
                  children: List.generate(
                    3,
                    (_) => const AppSkeletonListCard(),
                  ),
                ),
              )
            else if (groups.isEmpty)
              AppEmptyState(
                icon: Iconsax.people5,
                title: _groups.isEmpty
                    ? 'Travel is better together'
                    : 'No crews match that',
                message: _groups.isEmpty
                    ? 'You are not in any groups yet.'
                    : 'No groups match your search or filters.',
              )
            else
              for (final group in groups)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: GroupListCard(
                    group: group,
                    onTap: () => _openGroup(group),
                  ),
                ),
          ],
        ),
      ),
      floatingActionButton: widget.selectGroupForTrip
          ? null
          : Semantics(
              button: true,
              container: true,
              label: 'Group invitations',
              excludeSemantics: true,
              onTap: () => _showMessage('Group invitations are coming soon'),
              child: GestureDetector(
                onTap: () => _showMessage('Group invitations are coming soon'),
                child: Container(
                  width: 58,
                  height: 58,
                  decoration: BoxDecoration(
                    color: AppColors.primaryNavy,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: AppColors.secondaryDark,
                      width: 2,
                    ),
                    boxShadow: const [
                      BoxShadow(
                        color: AppColors.secondaryDark,
                        offset: Offset(0, 4),
                        blurRadius: 0,
                      ),
                    ],
                  ),
                  child: const Icon(
                    Iconsax.sms,
                    color: AppColors.white,
                    size: 24,
                  ),
                ),
              ),
            ),
      bottomNavigationBar: widget.selectGroupForTrip
          ? null
          : AppBottomNavigation(currentIndex: 3, onCreateTrip: _pickTripGroup),
    );
  }
}
