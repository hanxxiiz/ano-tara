import 'package:flutter/material.dart';
import 'package:anotara/components/molecules/app_toast.dart';
import 'package:iconsax/iconsax.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../app_routes.dart';
import '../../components/molecules/app_empty_state.dart';
import '../../components/molecules/app_segmented_tabs.dart';
import '../../components/organisms/app_bottom_navigation.dart';
import '../../components/atoms/app_button.dart';
import '../../components/atoms/app_avatar.dart';
import '../../components/atoms/app_filter_button.dart';
import '../../components/atoms/app_tap_bounce.dart';
import '../../components/organisms/app_main_top_bar.dart';
import '../../components/organisms/availability_calendar.dart';
import '../../components/organisms/group_header_organism.dart';
import '../../components/organisms/group_trip_card.dart';
import '../../components/molecules/app_search_filter_bar.dart';
import '../../components/organisms/group_member_card.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/app_typography.dart';
import '../../core/theme/slide_page_route.dart';
import '../../core/theme/smooth_page_route.dart';
import '../../features/profile/presentation/screens/member_profile_screen.dart';
import '../../features/itinerary/presentation/screens/itinerary_screen.dart';
import '../../features/trips/presentation/screens/create_trip_screen.dart';
import '../../features/trips/presentation/screens/edit_trip_screen.dart';
import '../../features/groups/presentation/widgets/data/group_exceptions.dart';
import '../../features/groups/presentation/widgets/data/group_mappers.dart';
import '../../features/groups/presentation/widgets/data/group_repository.dart';
import 'availability_repository.dart';
import '../../models/group_models.dart';
import 'edit_group_screen.dart';
import 'group_sheets.dart';

enum GroupTab { trips, availability, members }

/// 05.03 Group details: header card plus Trips / Availability / Members tabs.
/// Tabs are sibling destinations that swap content in place.
class GroupDetailsScreen extends StatefulWidget {
  final GroupDetails group;
  final GroupTab initialTab;

  /// Trip shown in the header, e.g. the trip tapped on Home.
  final String? focusedTripId;

  final GroupRepository? repository;

  const GroupDetailsScreen({
    super.key,
    required this.group,
    this.initialTab = GroupTab.trips,
    this.focusedTripId,
    this.repository,
  });

  @override
  State<GroupDetailsScreen> createState() => _GroupDetailsScreenState();
}

class _GroupDetailsScreenState extends State<GroupDetailsScreen> {
  late GroupDetails _group = widget.group;
  late GroupTab _tab = widget.initialTab;
  late String? _focusedTripId = widget.focusedTripId;
  late final GroupRepository _repo = widget.repository ?? GroupRepository();
  late final AvailabilityRepository _availabilityRepo =
      AvailabilityRepository();

  RealtimeChannel? _availabilityChannel;
  bool _availabilityLoading = false;

  /// Re-reads name, description and members from the database.
  Future<void> _reloadGroup() async {
    try {
      final bundle = await _repo.loadGroup(_group.id);
      if (!mounted) return;
      final fresh = groupDetailsFrom(bundle);
      setState(() {
        _group = _group.copyWith(
          name: fresh.name,
          description: fresh.description,
          members: fresh.members,
          avatarUrl: fresh.avatarUrl,
        );
      });
    } on GroupException catch (e) {
      if (mounted) _showMessage(e.message);
    }
  }

  void _subscribeToAvailability() {
    _availabilityChannel?.unsubscribe();

    _availabilityChannel = Supabase.instance.client
        .channel('availability:${_group.id}')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'member_availability',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'group_id',
            value: _group.id,
          ),
          callback: (_) {
            // Reload the current month snapshot. This also handles DELETE events.
            _reloadAvailabilityMonth();
          },
        )
        .subscribe();
  }

  Future<void> _reloadAvailabilityMonth() async {
    setState(() => _availabilityLoading = true);

    try {
      final rows = await _availabilityRepo.loadMonth(
        _group.id,
        _availabilityMonth,
      );

      final availability = <String, Set<DateTime>>{};

      for (final row in rows) {
        // The existing GroupDetails model represents only available dates.
        if (row['status'] != 'available') continue;

        final userId = row['user_id'] as String;
        final parsed = DateTime.parse(row['available_on'] as String);
        final day = DateTime(parsed.year, parsed.month, parsed.day);

        availability.putIfAbsent(userId, () => <DateTime>{}).add(day);
      }

      if (!mounted) return;
      setState(() {
        _group = _group.copyWith(availability: availability);
        _availabilityLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _availabilityLoading = false);
      _showMessage('Could not load availability: $error');
    }
  }

  /// Trip shown in the header, chosen on Home or by tapping a trip card.
  GroupTrip? get _focusedTrip {
    for (final trip in _group.trips) {
      if (trip.id == _focusedTripId) return trip;
    }
    return null;
  }

  TripFilter _tripFilter = const TripFilter();
  MemberFilter _memberFilter = const MemberFilter();
  final _memberSearchController = TextEditingController();
  String _memberQuery = '';
  DateTime _availabilityMonth = DateTime(
    DateTime.now().year,
    DateTime.now().month,
  );

  /// Members whose dates feed the heat map. Null means everyone ("All").
  Set<String>? _availabilityMemberIds;

  Future<void> _openAvailabilityFilter() async {
    final everyone = {for (final m in _group.availabilityMembers) m.id};
    final picked = await showAvailabilityFilterSheet(
      context,
      members: _group.availabilityMembers,
      selectedIds: _availabilityMemberIds ?? everyone,
    );
    if (picked == null || !mounted) return;
    setState(() {
      // Collapse back to "All" when every member is ticked.
      _availabilityMemberIds = picked.containsAll(everyone) ? null : picked;
    });
  }

  @override
  void initState() {
    super.initState();
    _reloadAvailabilityMonth();
    _subscribeToAvailability();
  }

  @override
  void dispose() {
    _memberSearchController.dispose();
    super.dispose();
  }

  void _showMessage(String message) {
    showAppToast(context, message);
  }

  Future<void> _openTripFilter() async {
    final filter = await showFilterTripsSheet(context, current: _tripFilter);
    if (filter != null) setState(() => _tripFilter = filter);
  }

  Future<void> _openMemberFilter() async {
    final filter = await showFilterMembersSheet(
      context,
      current: _memberFilter,
    );
    if (filter != null) setState(() => _memberFilter = filter);
  }

  Future<void> _editMyAvailability() async {
    final dates = await showMyAvailabilitySheet(
      context,
      groupName: _group.name,
      initialMonth: _availabilityMonth,
      selected: _group.myAvailability,
    );
    if (!mounted || dates == null) return;
    try {
      await _availabilityRepo.saveAvailableDates(
        _group.id,
        _availabilityMonth,
        dates,
      );
      await _reloadAvailabilityMonth();
      if (mounted) _showMessage('Your availability was updated');
    } catch (error) {
      if (mounted) {
        _showMessage('Could not save availability: $error');
      }
    }
  }

  Future<void> _confirmRemoveMember(GroupMember member) async {
    if (!_group.isOrganizer) return;
    final confirmed = await showRemoveMemberSheet(
      context,
      memberName: member.name,
    );
    if (!mounted || !confirmed) return;
    try {
      await _repo.removeMember(_group.id, member.id);
    } on GroupException catch (e) {
      if (mounted) _showMessage(e.message);
      return;
    }
    if (!mounted) return;
    await _reloadGroup();
    if (mounted) _showMessage('${member.name} was removed from the group');
  }

  Future<void> _openGroupActions() async {
    if (!_group.isOrganizer) return;
    final action = await showGroupActionsSheet(context);
    if (!mounted || action == null) return;

    switch (action) {
      case GroupAction.editGroup:
        final updated = await Navigator.of(context).push<GroupDetails>(
          SmoothPageRoute(
            page: EditGroupScreen(group: _group, repository: _repo),
          ),
        );
        if (!mounted || updated == null) return;
        setState(() => _group = updated);
        await _reloadGroup();
        _showMessage('Group details updated');
      case GroupAction.inviteMembers:
        final people = await showInviteMembersSheet(
          context,
          excludeIds: {for (final m in _group.members) m.id},
          groupId: _group.id,
          repository: _repo,
        );
        if (!mounted || people == null || people.isEmpty) return;
        final sent = <UserProfile>[];
        final failed = <String>[];
        for (final person in people) {
          try {
            await _repo.sendInvitation(_group.id, person.id);
            sent.add(person);
          } on GroupException {
            failed.add(person.name);
          }
        }
        if (!mounted) return;
        if (sent.isNotEmpty) setState(() => _group = _group.withInvited(sent));
        _showMessage(
          failed.isNotEmpty
              ? 'Couldn\'t invite: ${failed.join(', ')}'
              : sent.length == 1
              ? 'Invitation sent to ${sent.single.name}'
              : 'Invitations sent to ${sent.length} people',
        );
      case GroupAction.inviteCode:
        await showShareGroupCodeSheet(
          context,
          groupId: _group.id,
          repository: _repo,
        );
      case GroupAction.deleteGroup:
        final confirmed = await showDeleteGroupSheet(
          context,
          groupName: _group.name,
        );
        if (!mounted || !confirmed) return;
        try {
          await _repo.deleteGroup(_group.id);
        } on GroupException catch (e) {
          if (mounted) _showMessage(e.message);
          return;
        }
        if (!mounted) return;
        Navigator.of(context).pop(); // the list reloads when it regains focus
    }
  }

  /// 07.11: opens the selected trip's itinerary on its first day.
  void _openItinerary(GroupTrip trip) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ItineraryScreen(
          tripId: trip.id,
          destination: trip.location,
          tripDays: trip.days,
        ),
      ),
    );
  }

  /// 08.01 Create Trip → ready screen; shows the new trip afterwards.
  Future<void> _planTrip() async {
    final result = await Navigator.of(context).push<CreateTripResult>(
      SmoothPageRoute(page: CreateTripScreen(group: _group)),
    );
    if (result == null || !mounted) return;
    setState(() {
      _group = _group.withTrip(result.trip);
      _focusedTripId = result.trip.id;
      _tab = GroupTab.trips;
    });
    if (result.action == TripReadyAction.planItinerary) {
      _openItinerary(result.trip);
    }
  }

  Future<void> _editTrip(GroupTrip trip) async {
    final updated = await Navigator.of(context).push<GroupTrip>(
      SmoothPageRoute(
        page: EditTripScreen.forGroup(group: _group, trip: trip),
      ),
    );
    if (updated == null || !mounted) return;
    setState(() => _group = _group.withTrip(updated));
    _showMessage('Trip details updated');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.white,
      appBar: AppMainTopBar(
        onNotificationTap: () =>
            Navigator.of(context).pushNamed(AppRoutes.notifications),
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 13, 16, 24),
          children: [
            GroupHeaderOrganism(
              // The selected trip takes over the header; otherwise the group.
              groupName: _focusedTrip?.title ?? _group.name,
              avatarUrl: _group.avatarUrl,
              isOrganizer: _group.isOrganizer,
              memberNames: _focusedTrip?.memberNames ?? _group.memberNames,
              onPlanTripTap: _planTrip,
              onMenuTap: _openGroupActions,
              avatarName: _group.name,
            ),
            if (_focusedTrip != null) ...[
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: AppButton(
                      text: 'View Itinerary',
                      variant: AppButtonVariant.secondary,
                      size: AppButtonSize.small,
                      borderRadius: 16,
                      iconLeading: const Icon(
                        Iconsax.routing,
                        size: 18,
                        color: AppColors.secondaryDark,
                      ),
                      onPressed: () => _openItinerary(_focusedTrip!),
                    ),
                  ),
                  if (_group.isOrganizer) ...[
                    const SizedBox(width: 12),
                    Expanded(
                      child: AppButton(
                        text: 'Edit Trip',
                        variant: AppButtonVariant.secondary,
                        size: AppButtonSize.small,
                        borderRadius: 16,
                        iconLeading: const Icon(
                          Iconsax.edit_2,
                          size: 18,
                          color: AppColors.secondaryDark,
                        ),
                        onPressed: () => _editTrip(_focusedTrip!),
                      ),
                    ),
                  ],
                ],
              ),
            ],
            const SizedBox(height: 18),
            AppSegmentedTabs<GroupTab>(
              tabs: GroupTab.values,
              selectedTab: _tab,
              labelBuilder: (tab) => switch (tab) {
                GroupTab.trips => 'Trips',
                GroupTab.availability => 'Availability',
                GroupTab.members => 'Members',
              },
              onTabChanged: (tab) => setState(() => _tab = tab),
            ),
            const SizedBox(height: 18),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: KeyedSubtree(
                key: ValueKey(_tab),
                child: switch (_tab) {
                  GroupTab.trips => _buildTripsTab(),
                  GroupTab.availability => _buildAvailabilityTab(),
                  GroupTab.members => _buildMembersTab(),
                },
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: AppBottomNavigation(
        currentIndex: 1,
        onCreateTrip: _planTrip,
      ),
    );
  }

  Widget _buildMembersTab() {
    final members = _memberFilter.apply(_group.members, query: _memberQuery);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 4),
        AppSearchFilterBar(
          hintText: 'Search members...',
          controller: _memberSearchController,
          onChanged: (value) => setState(() => _memberQuery = value),
          onFilterTap: _openMemberFilter,
        ),
        const SizedBox(height: 24),
        if (members.isEmpty)
          _EmptyState(
            icon: Iconsax.profile_2user5,
            title: 'No travel buddies here',
            message: _group.members.isEmpty
                ? 'No members in this group yet.'
                : 'No members match your search or filters.',
          )
        else
          for (final member in members)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: GroupMemberCard(
                member: member,
                // Organizer-only; organizers cannot remove themselves.
                onRemove: _group.isOrganizer && !member.isCurrentUser
                    ? () => _confirmRemoveMember(member)
                    : null,
                onTap: () => Navigator.of(context).push(
                  SlidePageRoute<void>(
                    page: MemberProfileScreen(member: member),
                  ),
                ),
              ),
            ),
      ],
    );
  }

  Widget _buildAvailabilityTab() {
    // Pending invitees can't mark dates yet, so they don't count.
    final candidates = _group.availabilityMembers;
    // Drop ids of members who have since left or been removed.
    final ids = _availabilityMemberIds?.intersection({
      for (final m in candidates) m.id,
    });
    final selected = [
      for (final m in candidates)
        if (ids == null || ids.contains(m.id)) m,
    ];
    final total = selected.length;
    final bestDates = _group.bestDates(_availabilityMonth, memberIds: ids);
    int countOn(DateTime day) => _group.availableOn(day, memberIds: ids).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            AvailabilityMonthNav(
              month: _availabilityMonth,
              onPrevious: () {
                setState(() {
                  _availabilityMonth = DateTime(
                    _availabilityMonth.year,
                    _availabilityMonth.month - 1,
                  );
                });
                _reloadAvailabilityMonth();
              },
              onNext: () {
                setState(() {
                  _availabilityMonth = DateTime(
                    _availabilityMonth.year,
                    _availabilityMonth.month + 1,
                  );
                });
                _reloadAvailabilityMonth();
              },
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: ids == null || selected.isEmpty
                    ? AppFilterButton(
                        label: ids == null ? 'All members' : 'No members',
                        hasActiveFilters: ids != null,
                        semanticLabel: ids == null
                            ? 'Filter availability, showing all members'
                            : 'Filter availability, showing no members',
                        onTap: _openAvailabilityFilter,
                      )
                    : _SelectedMembersFilterButton(
                        names: [for (final m in selected) m.name],
                        onTap: _openAvailabilityFilter,
                      ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (_availabilityLoading)
          const Padding(
            padding: EdgeInsets.all(12),
            child: Center(child: CircularProgressIndicator()),
          ),
        AvailabilityCalendar(
          month: _availabilityMonth,
          dayStyle: (day) => AvailabilityDayStyle.heat(countOn(day), total),
          dayLabel: (day) => '${countOn(day)} of $total available',
        ),
        const SizedBox(height: 10),
        AvailabilityHeatLegend(total: total),
        const SizedBox(height: 18),
        AppButton(
          text: 'Edit Availability',
          variant: AppButtonVariant.primaryOrange,
          borderRadius: 16,
          customHeight: 50,
          onPressed: _editMyAvailability,
        ),
        const SizedBox(height: 28),
        Text(
          'Best Dates',
          style: AppTypography.h3.copyWith(
            color: AppColors.secondaryDark,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 14),
        if (bestDates.isEmpty)
          _EmptyState(
            icon: Iconsax.calendar_search5,
            title: 'No dates lined up yet',
            message: total == 0
                ? 'Select at least one member to see their availability.'
                : ids == null
                ? 'No one has marked their availability this month yet.'
                : 'The selected members have no available dates this month.',
          )
        else
          for (final date in bestDates)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: BestDateCard(
                date: date,
                availableNames: [
                  for (final m in _group.availableOn(date, memberIds: ids))
                    m.name,
                ],
                totalMembers: total,
              ),
            ),
      ],
    );
  }

  Widget _buildTripsTab() {
    final trips = _tripFilter.apply(_group.trips);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: _FilterChipButton(
            isActive: !_tripFilter.isDefault,
            onTap: _openTripFilter,
            semanticLabel: 'Filter trips',
          ),
        ),
        const SizedBox(height: 14),
        if (trips.isEmpty)
          _EmptyState(
            icon: Iconsax.airplane5,
            title: 'Your next adventure awaits',
            message: _group.trips.isEmpty
                ? 'No trips planned for this group yet.'
                : 'No trips match these filters.',
          )
        else
          for (final trip in trips)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: GroupTripCard(
                trip: trip,
                onTap: () => setState(() => _focusedTripId = trip.id),
                onArrowTap: _group.isOrganizer ? _openGroupActions : null,
              ),
            ),
      ],
    );
  }
}

class _EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;

  const _EmptyState({
    required this.icon,
    required this.title,
    required this.message,
  });

  @override
  Widget build(BuildContext context) => AppEmptyState(
    icon: icon,
    title: title,
    message: message,
    padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 12),
  );
}

class _FilterChipButton extends StatelessWidget {
  final bool isActive;
  final String semanticLabel;
  final VoidCallback onTap;

  const _FilterChipButton({
    required this.isActive,
    required this.onTap,
    this.semanticLabel = 'Filter trips',
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: isActive ? '$semanticLabel, filters applied' : semanticLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Container(
            constraints: const BoxConstraints(minWidth: 102, minHeight: 28),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
            decoration: BoxDecoration(
              color: AppColors.secondaryLight,
              borderRadius: BorderRadius.circular(9),
              border: Border.all(color: AppColors.secondaryDark, width: 2),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(
                  kFilterIcon,
                  size: 15,
                  color: AppColors.secondaryDark,
                ),
                const SizedBox(width: 8),
                Text(
                  'Filter',
                  style: AppTypography.bodySmall.copyWith(
                    color: AppColors.secondaryDark,
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
                if (isActive) ...[
                  const SizedBox(width: 6),
                  Container(
                    width: 7,
                    height: 7,
                    decoration: const BoxDecoration(
                      color: AppColors.primaryOrange,
                      shape: BoxShape.circle,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Availability filter when only some members are picked: the filter icon
/// followed by the picked members' initials, overlapping.
class _SelectedMembersFilterButton extends StatelessWidget {
  const _SelectedMembersFilterButton({
    required this.names,
    required this.onTap,
  });

  final List<String> names;
  final VoidCallback onTap;

  static const int _maxVisible = 4;
  static const double _tokenSize = 26;

  @override
  Widget build(BuildContext context) {
    final visible = names.take(_maxVisible).toList();
    final extra = names.length - visible.length;
    const step = _tokenSize * 0.78;

    return AppTapBounce(
      onTap: onTap,
      semanticLabel:
          'Filter availability, showing ${names.length} members: '
          '${names.join(', ')}',
      builder: (context, pressed) => Container(
        padding: const EdgeInsets.fromLTRB(10, 4, 6, 4),
        decoration: BoxDecoration(
          color: const Color(0xFFE9E7E7),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.secondaryDark, width: 1.5),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(kFilterIcon, size: 18, color: AppColors.secondaryDark),
            const SizedBox(width: 8),
            SizedBox(
              width: _tokenSize + (visible.length - 1) * step,
              height: _tokenSize,
              child: Stack(
                children: [
                  for (int i = 0; i < visible.length; i++)
                    Positioned(
                      left: i * step,
                      child: Container(
                        width: _tokenSize,
                        height: _tokenSize,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: AppColors.semanticYellow,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: AppColors.secondaryDark,
                            width: 1.5,
                          ),
                        ),
                        child: Text(
                          AppInitialsTokenRow.initialsOf(visible[i]),
                          style: const TextStyle(
                            fontFamily: 'Urbanist',
                            color: AppColors.secondaryDark,
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            height: 1,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (extra > 0) ...[
              const SizedBox(width: 4),
              Text(
                '+$extra',
                style: const TextStyle(
                  fontFamily: 'Urbanist',
                  color: AppColors.secondaryDark,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
            const SizedBox(width: 2),
          ],
        ),
      ),
    );
  }
}
