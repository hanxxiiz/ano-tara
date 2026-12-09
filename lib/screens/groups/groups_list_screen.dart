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
import '../../core/theme/container_transform_route.dart';
import '../../features/itinerary/presentation/screens/itinerary_screen.dart';
import '../../features/trips/presentation/screens/create_trip_screen.dart';
import '../../features/trips/presentation/screens/trip_overview_screen.dart';
import '../../features/trips/data/trip_repository.dart' show TripRepository;
import '../../models/group_models.dart';
import '../../features/groups/presentation/widgets/data/group_exceptions.dart';
import '../../features/groups/presentation/widgets/data/group_mappers.dart';
import '../../features/groups/presentation/widgets/data/group_repository.dart';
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
    this.repository,
  });

  final bool selectGroupForTrip;
  final List<GroupSummary>? initialGroups;
  final Map<String, GroupDetails> initialDetails;
  final GroupRepository? repository;

  @override
  State<GroupsListScreen> createState() => _GroupsListScreenState();
}

class _GroupsListScreenState extends State<GroupsListScreen> {
  late final GroupRepository _repo = widget.repository ?? GroupRepository();
  List<GroupSummary> _groups = [];
  bool _loading = true;
  String? _error;

  /// Details passed in by tests or by the "pick a group for a trip" screen.
  late final Map<String, GroupDetails> _created = {...widget.initialDetails};
  GroupFilter _filter = const GroupFilter();
  String _query = '';

  @override
  void initState() {
    super.initState();
    final initial = widget.initialGroups;
    if (initial != null) {
      _groups = initial.toList();
      _loading = false;
    } else {
      _load();
    }
    GroupRepository.changes.addListener(_onGroupsChanged);
    TripRepository.instance.tripsNotifier.addListener(_onGroupsChanged);
  }

  @override
  void dispose() {
    GroupRepository.changes.removeListener(_onGroupsChanged);
    TripRepository.instance.tripsNotifier.removeListener(_onGroupsChanged);
    super.dispose();
  }

  void _onGroupsChanged() {
    if (mounted) _load();
  }

  int _loadGeneration = 0;

  Future<void> _load() async {
    if (widget.initialGroups != null) return;
    final generation = ++_loadGeneration;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await _repo.myGroupsDetailed();
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _groups = [for (final row in rows) groupSummaryFromRow(row)];
        _loading = false;
      });
    } catch (e) {
      // Any failure (including a mapping error) must end the spinner.
      debugPrint('Loading groups failed: $e');
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _error = e is GroupException
            ? e.message
            : 'Couldn\'t load your groups.';
        _loading = false;
      });
    }
  }

  Future<GroupDetails> _detailsFor(GroupSummary group) async {
    if (widget.initialGroups != null) {
      return _created[group.id] ??
          GroupDetails.sample(group.name, role: group.role);
    }
    return groupDetailsFrom(await _repo.loadGroup(group.id));
  }

  void _showMessage(String message) {
    showAppToast(context, message);
  }

  Future<void> _openFilter() async {
    final filter = await showFilterGroupsSheet(context, current: _filter);
    if (!mounted || filter == null) return;
    setState(() => _filter = filter);
  }

  Future<void> _openGroup(GroupSummary group, BuildContext itemContext) async {
    final GroupDetails details;
    try {
      details = await _detailsFor(group);
    } on GroupException catch (e) {
      if (mounted) _showMessage(e.message);
      return;
    }
    if (!mounted) return;
    if (widget.selectGroupForTrip) {
      if (!details.isOrganizer) {
        _showMessage('Only the group organizer can plan a trip.');
        return;
      }
      _planTrip(details);
      return;
    }
    // Grows the tapped card into the group screen (container transform).
    await Navigator.of(context).push(
      containerTransformRoute<void>(
        // ignore: use_build_context_synchronously
        itemContext,
        page: GroupDetailsScreen(group: details),
        radius: 15,
      ),
    );
    if (mounted) _load(); // picks up edits, removals, deletion
  }

  Future<void> _openGroupById(String groupId) async {
    final GroupDetails details;
    try {
      details = groupDetailsFrom(await _repo.loadGroup(groupId));
    } on GroupException catch (e) {
      if (mounted) _showMessage(e.message);
      return;
    }
    if (!mounted) return;
    await Navigator.of(context).push(
      SmoothPageRoute(
        page: GroupDetailsScreen(group: details, repository: _repo),
      ),
    );
    if (mounted) _load();
  }

  // void _pickTripGroup() {
  //   Navigator.of(context).push(
  //     SmoothPageRoute(
  //       page: GroupsListScreen(
  //         selectGroupForTrip: true,
  //         initialGroups: _groups,
  //         initialDetails: _created,
  //       ),
  //     ),
  //   );
  // }

  void _pickTripGroup() {
    Navigator.of(context).push(
      SmoothPageRoute(
        page: GroupsListScreen(
          selectGroupForTrip: true,
          repository: widget.repository,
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
          repository: _repo,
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
    } else {
      navigator.push<void>(
        MaterialPageRoute(
          builder: (_) =>
              TripOverviewScreen(tripId: result.trip.id, groupId: group.id),
        ),
      );
    }
  }

  Future<void> _createGroup() async {
    final groupId = await Navigator.of(context).push<String>(
      SlideUpPageRoute(page: CreateGroupScreen(repository: _repo)),
    );
    if (!mounted || groupId == null) return;
    await _openGroupById(groupId);
  }

  /// Enter code → success or invalid. Try Again on an invalid code reopens
  /// the code sheet; the joined group appears in the list.
  Future<void> _joinWithCode() async {
    while (true) {
      final code = await showJoinGroupSheet(context);
      if (!mounted || code == null) return;

      final RedeemResult result;
      try {
        result = await _repo.redeemCode(code);
      } on GroupException catch (e) {
        if (mounted) _showMessage(e.message);
        return;
      }
      if (!mounted) return;

      if (!result.success) {
        final message = result.message.trim();
        final isInvalidCode =
            message.isEmpty ||
            message == 'That code is not valid.' ||
            message == 'Invalid or expired invitation code.';
        final tryAgain = isInvalidCode
            ? await showInvalidCodeSheet(
                context,
                message: message.isEmpty ? null : message,
              )
            : await showJoinCodeErrorSheet(context, message: message);
        if (!mounted || !tryAgain) return;
        continue;
      }

      final viewGroup = result.alreadyMember
          ? await showAlreadyMemberSheet(
              context,
              groupName: result.groupName ?? 'the group',
            )
          : await showJoinSuccessSheet(
              context,
              groupName: result.groupName ?? 'the group',
            );
      if (!mounted || !viewGroup) return;
      final joinedId = result.groupId;
      if (joinedId != null) _openGroupById(joinedId);
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    final eligibleGroups = widget.selectGroupForTrip
        ? _groups.where((group) => group.role == GroupRole.organizer).toList()
        : _groups;
    final groups = _filter.apply(eligibleGroups, query: _query);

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
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 96),
          children: [
            AppSearchFilterBar(
              hintText: 'Search groups...',
              onChanged: (value) => setState(() => _query = value),
              onFilterTap: _openFilter,
              showFilterButton: !widget.selectGroupForTrip,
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
            SizedBox(height: widget.selectGroupForTrip ? 6 : 22),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: AppSkeleton(
                  label: 'Loading groups',
                  child: Column(
                    spacing: 16,
                    children: [
                      AppSkeletonListCard(),
                      AppSkeletonListCard(),
                      AppSkeletonListCard(),
                    ],
                  ),
                ),
              )
            else if (_error != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 40),
                child: Column(
                  children: [
                    Text(
                      _error!,
                      textAlign: TextAlign.center,
                      style: AppTypography.bodySmall.copyWith(
                        color: AppColors.carla,
                      ),
                    ),
                    const SizedBox(height: 12),
                    AppButton(
                      text: 'Try Again',
                      variant: AppButtonVariant.secondary,
                      borderRadius: 16,
                      customHeight: 46,
                      isFullWidth: false,
                      onPressed: _load,
                    ),
                  ],
                ),
              )
            else if (groups.isEmpty)
              AppEmptyState(
                icon: widget.selectGroupForTrip
                    ? Iconsax.profile_2user5
                    : Iconsax.people,
                title: eligibleGroups.isEmpty
                    ? widget.selectGroupForTrip
                          ? 'No groups to plan with yet'
                          : 'No groups yet'
                    : 'No groups found',
                message: eligibleGroups.isEmpty
                    ? widget.selectGroupForTrip
                          ? 'Create a group to start planning a trip together.'
                          : 'Create a group or join one with a code.'
                    : widget.selectGroupForTrip
                    ? 'Try a different search.'
                    : 'Try a different search or filter.',
                action: widget.selectGroupForTrip && eligibleGroups.isEmpty
                    ? AppButton(
                        text: 'Create Group',
                        isFullWidth: false,
                        customHeight: 44,
                        borderRadius: 14,
                        onPressed: _createGroup,
                      )
                    : null,
              )
            else
              for (final group in groups)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Builder(
                    builder: (itemContext) => GroupListCard(
                      group: group,
                      onTap: () => _openGroup(group, itemContext),
                    ),
                  ),
                ),
          ],
        ),
      ),

      bottomNavigationBar: widget.selectGroupForTrip
          ? null
          : AppBottomNavigation(currentIndex: 3, onCreateTrip: _pickTripGroup),
    );
  }
}
