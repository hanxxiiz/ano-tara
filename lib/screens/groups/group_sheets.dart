import 'dart:async';
import 'package:flutter/material.dart';
import 'package:anotara/components/molecules/app_toast.dart';
import 'package:flutter/services.dart';
import 'package:iconsax/iconsax.dart';

import '../../components/atoms/app_avatar.dart';
import '../../components/atoms/app_button.dart';
import '../../components/atoms/app_icon.dart';
import '../../components/atoms/app_input_field.dart';
import '../../components/molecules/app_bottom_sheet.dart';
import '../../components/molecules/app_filter_sort_sheet.dart';
import '../../components/molecules/app_radio_option.dart';
import '../../components/molecules/success_animation.dart';
import '../../components/organisms/availability_calendar.dart';
import '../../components/organisms/availability_member_filter.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/app_typography.dart';
import '../../models/group_models.dart';
import '../../features/groups/presentation/widgets/data/group_exceptions.dart';
import '../../features/groups/presentation/widgets/data/group_mappers.dart';
import '../../features/groups/presentation/widgets/data/group_repository.dart';

// =============================================================================
// 05.14 Filter Trips
// =============================================================================

/// Returns the chosen filter, or null if the sheet was dismissed.
Future<TripFilter?> showFilterTripsSheet(
  BuildContext context, {
  required TripFilter current,
}) async {
  final result = await showAppBottomSheet<(TripStatus?, TripSort)>(
    context,
    isFilter: true,
    builder: (_) => AppFilterSortSheet<TripStatus?, TripSort>(
      title: 'Filter Trips',
      filterTitle: 'Trip Status',
      filterOptions: [null, ...TripStatus.values],
      filterLabel: (status) => status?.label ?? 'All Trips',
      initialFilter: current.status,
      defaultFilter: null,
      sortOptions: TripSort.values,
      sortLabel: (sort) => sort.label,
      initialSort: current.sort,
      defaultSort: TripSort.dateNewest,
    ),
  );
  return result == null ? null : TripFilter(status: result.$1, sort: result.$2);
}

// =============================================================================
// 05.11 Filter Members
// =============================================================================

/// Returns the chosen filter, or null if the sheet was dismissed.
Future<MemberFilter?> showFilterMembersSheet(
  BuildContext context, {
  required MemberFilter current,
}) async {
  final result = await showAppBottomSheet<(MemberStatus?, MemberSort)>(
    context,
    isFilter: true,
    builder: (_) => AppFilterSortSheet<MemberStatus?, MemberSort>(
      title: 'Filter Members',
      filterTitle: 'Membership Status',
      filterOptions: [null, ...MemberStatus.values],
      filterLabel: (status) => status?.label ?? 'All Members',
      initialFilter: current.status,
      defaultFilter: null,
      sortOptions: MemberSort.values,
      sortLabel: (sort) => sort.label,
      initialSort: current.sort,
      defaultSort: MemberSort.nameAz,
    ),
  );
  return result == null
      ? null
      : MemberFilter(status: result.$1, sort: result.$2);
}

// =============================================================================
// Filter Availability (multiple choice)
// =============================================================================

/// Lets the user tick which members feed the availability heat map.
/// Returns the ticked member ids, or null if the sheet was dismissed.
Future<Set<String>?> showAvailabilityFilterSheet(
  BuildContext context, {
  required List<GroupMember> members,
  required Set<String> selectedIds,
}) {
  return showAppBottomSheet<Set<String>>(
    context,
    isFilter: true,
    builder: (_) =>
        _AvailabilityFilterSheet(members: members, initial: selectedIds),
  );
}

class _AvailabilityFilterSheet extends StatefulWidget {
  final List<GroupMember> members;
  final Set<String> initial;

  const _AvailabilityFilterSheet({
    required this.members,
    required this.initial,
  });

  @override
  State<_AvailabilityFilterSheet> createState() =>
      _AvailabilityFilterSheetState();
}

class _AvailabilityFilterSheetState extends State<_AvailabilityFilterSheet> {
  late final Set<String> _selected = {...widget.initial};

  void _toggle(GroupMember member) => setState(() {
    if (!_selected.remove(member.id)) _selected.add(member.id);
  });

  @override
  Widget build(BuildContext context) {
    return AppBottomSheet(
      title: 'Filter Availability',
      showTitleMarker: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(top: 14, bottom: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const AppSheetSectionTitle('Show Members'),
                  const SizedBox(height: 4),
                  Text(
                    'Pick everyone whose dates should count.',
                    style: AppTypography.bodySmall.copyWith(
                      color: AppColors.slate,
                    ),
                  ),
                  const SizedBox(height: 12),
                  AvailabilityMemberFilterPanel(
                    members: widget.members,
                    selectedIds: _selected,
                    onToggle: _toggle,
                  ),
                ],
              ),
            ),
          ),
          const _SheetDivider(),
          Row(
            children: [
              Expanded(
                child: AppButton(
                  text: 'Reset',
                  variant: AppButtonVariant.secondary,
                  borderRadius: 16,
                  customHeight: 50,
                  onPressed: () => setState(
                    () => _selected
                      ..clear()
                      ..addAll({for (final m in widget.members) m.id}),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: AppButton(
                  text: 'Apply Filters',
                  borderRadius: 16,
                  customHeight: 50,
                  onPressed: () => Navigator.of(context).pop({..._selected}),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// =============================================================================
// 05.18 Filter Groups
// =============================================================================

/// Returns the chosen filter, or null if the sheet was dismissed.
Future<GroupFilter?> showFilterGroupsSheet(
  BuildContext context, {
  required GroupFilter current,
}) {
  return showAppBottomSheet<GroupFilter>(
    context,
    isFilter: true,
    builder: (_) => _FilterGroupsSheet(initial: current),
  );
}

class _FilterGroupsSheet extends StatefulWidget {
  final GroupFilter initial;

  const _FilterGroupsSheet({required this.initial});

  @override
  State<_FilterGroupsSheet> createState() => _FilterGroupsSheetState();
}

class _FilterGroupsSheetState extends State<_FilterGroupsSheet> {
  late GroupActivity? _activity = widget.initial.activity;
  late GroupRole? _role = widget.initial.role;
  late GroupSort _sort = widget.initial.sort;

  List<Widget> _options<T>(
    List<T> options,
    String Function(T) label,
    T selected,
    ValueChanged<T> onSelect,
  ) {
    return [
      for (final option in options)
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: AppRadioOption(
            label: label(option),
            isSelected: selected == option,
            onTap: () => setState(() => onSelect(option)),
          ),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return AppBottomSheet(
      title: 'Filter Groups',
      showTitleMarker: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(top: 14, bottom: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const AppSheetSectionTitle('Group Activity'),
                  const SizedBox(height: 10),
                  ..._options<GroupActivity?>(
                    [null, ...GroupActivity.values],
                    (activity) => activity?.label ?? 'All Activity',
                    _activity,
                    (activity) => _activity = activity,
                  ),
                  const _SheetDivider(),
                  const AppSheetSectionTitle('Your Role'),
                  const SizedBox(height: 10),
                  ..._options<GroupRole?>(
                    [null, ...GroupRole.values],
                    (role) => role?.label ?? 'All Roles',
                    _role,
                    (role) => _role = role,
                  ),
                  const _SheetDivider(),
                  const AppSheetSectionTitle('Sort By'),
                  const SizedBox(height: 10),
                  ..._options<GroupSort>(
                    GroupSort.values,
                    (sort) => sort.label,
                    _sort,
                    (sort) => _sort = sort,
                  ),
                ],
              ),
            ),
          ),
          const _SheetDivider(),
          Row(
            children: [
              Expanded(
                child: AppButton(
                  text: 'Reset',
                  variant: AppButtonVariant.secondary,
                  borderRadius: 16,
                  customHeight: 50,
                  onPressed: () => setState(() {
                    _activity = null;
                    _role = null;
                    _sort = GroupSort.newest;
                  }),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: AppButton(
                  text: 'Apply Filters',
                  borderRadius: 16,
                  customHeight: 50,
                  onPressed: () => Navigator.of(context).pop(
                    GroupFilter(activity: _activity, role: _role, sort: _sort),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// =============================================================================
// 05.10 Group Actions (organizer menu)
// =============================================================================

enum GroupAction {
  editGroup,
  inviteMembers,
  inviteCode,
  deleteGroup,
  leaveGroup,
}

/// Organizer-only menu. Returns the tapped action, or null if dismissed.
Future<GroupAction?> showGroupActionsSheet(
  BuildContext context, {
  bool isOrganizer = true,
}) {
  return showAppBottomSheet<GroupAction>(
    context,
    builder: (context) => AppBottomSheet(
      title: 'Group Actions',
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(top: 14),
        child: Column(
          children: [
            if (isOrganizer) ...[
              const _SheetDivider(spacing: 0),
              const _GroupActionTile(
                action: GroupAction.editGroup,
                icon: Iconsax.edit_2,
                title: 'Edit Group',
                subtitle: 'Update the group name, photo, and description.',
              ),
              const _SheetDivider(spacing: 0),
              const _GroupActionTile(
                action: GroupAction.inviteMembers,
                icon: Iconsax.user_add,
                title: 'Invite Members',
                subtitle:
                    'Search for friends or send invites to add new members.',
              ),
              const _SheetDivider(spacing: 0),
              const _GroupActionTile(
                action: GroupAction.inviteCode,
                icon: Iconsax.link_2,
                title: 'Group Invite Code',
                subtitle:
                    "Share your group's unique code so friends can join instantly.",
              ),
              const _SheetDivider(spacing: 0),
              const _GroupActionTile(
                action: GroupAction.deleteGroup,
                icon: Iconsax.trash,
                title: 'Delete Group',
                subtitle: 'Permanently remove this group and all of its data.',
                isDestructive: true,
              ),
            ] else ...[
              const _SheetDivider(spacing: 0),
              const _GroupActionTile(
                action: GroupAction.leaveGroup,
                icon: Iconsax.logout,
                title: 'Leave Group',
                subtitle: 'Leave this group and its trips.',
                isDestructive: true,
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

class _GroupActionTile extends StatelessWidget {
  final GroupAction action;
  final IconData icon;
  final String title;
  final String subtitle;
  final bool isDestructive;

  const _GroupActionTile({
    required this.action,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.isDestructive = false,
  });

  @override
  Widget build(BuildContext context) {
    final color = isDestructive
        ? AppColors.primaryOrange
        : AppColors.secondaryDark;

    return Semantics(
      button: true,
      child: InkWell(
        onTap: () => Navigator.of(context).pop(action),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Row(
            children: [
              SizedBox(width: 44, child: Icon(icon, size: 24, color: color)),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: AppTypography.titleLarge.copyWith(color: color),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: AppTypography.bodySmall.copyWith(
                        color: AppColors.slate,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              const Icon(
                Iconsax.arrow_right_3,
                size: 18,
                color: AppColors.secondaryDark,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// =============================================================================
// 05.13 My Availability
// =============================================================================

/// Lets the current user tap the dates they're free. Returns the full new
/// set of dates on "Update Availability", or null if dismissed.
Future<Set<DateTime>?> showMyAvailabilitySheet(
  BuildContext context, {
  required String groupName,
  required DateTime initialMonth,
  required Set<DateTime> selected,
}) {
  return showAppBottomSheet<Set<DateTime>>(
    context,
    builder: (_) => _MyAvailabilitySheet(
      groupName: groupName,
      initialMonth: initialMonth,
      initialSelected: selected,
    ),
  );
}

class _MyAvailabilitySheet extends StatefulWidget {
  final String groupName;
  final DateTime initialMonth;
  final Set<DateTime> initialSelected;

  const _MyAvailabilitySheet({
    required this.groupName,
    required this.initialMonth,
    required this.initialSelected,
  });

  @override
  State<_MyAvailabilitySheet> createState() => _MyAvailabilitySheetState();
}

class _MyAvailabilitySheetState extends State<_MyAvailabilitySheet> {
  late DateTime _month = clampToCurrentMonth(widget.initialMonth);
  late final Set<DateTime> _selected = {...widget.initialSelected};

  void _toggle(DateTime day) {
    setState(() {
      if (!_selected.remove(day)) _selected.add(day);
    });
  }

  @override
  Widget build(BuildContext context) {
    return AppBottomSheet(
      title: 'My Availability',
      showTitleMarker: false,
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.groupName,
              style: AppTypography.bodySmall.copyWith(color: AppColors.slate),
            ),
            const _SheetDivider(),
            Align(
              alignment: Alignment.centerLeft,
              child: AvailabilityMonthNav(
                month: _month,
                onPrevious: () => setState(
                  () => _month = DateTime(_month.year, _month.month - 1),
                ),
                onNext: () => setState(
                  () => _month = DateTime(_month.year, _month.month + 1),
                ),
              ),
            ),
            const SizedBox(height: 14),
            AvailabilityCalendar(
              month: _month,
              onDayTap: _toggle,
              dayStyle: (day) => _selected.contains(day)
                  ? const AvailabilityDayStyle(
                      fill: AppColors.primaryOrange,
                      outlined: true,
                    )
                  : AvailabilityDayStyle.empty,
              dayLabel: (day) =>
                  _selected.contains(day) ? 'available' : 'not available',
            ),
            const SizedBox(height: 20),
            AppButton(
              text: 'Update Availability',
              variant: AppButtonVariant.primaryOrange,
              borderRadius: 16,
              customHeight: 50,
              onPressed: () => Navigator.of(context).pop(_selected),
            ),
          ],
        ),
      ),
    );
  }
}

// =============================================================================
// 05.09 Invite Members
// =============================================================================

/// Search people by username or exact email and multi-select. People whose id
/// is in [excludeIds] are hidden. Pass [groupId] for an existing group, or
/// leave it null while creating one. Returns the selection, or null.
Future<List<UserProfile>?> showInviteMembersSheet(
  BuildContext context, {
  required Set<String> excludeIds,
  String? groupId,
  GroupRepository? repository,
}) {
  return showAppBottomSheet<List<UserProfile>>(
    context,
    builder: (_) => _InviteMembersSheet(
      excludeIds: excludeIds,
      groupId: groupId,
      repository: repository ?? GroupRepository(),
    ),
  );
}

class _InviteMembersSheet extends StatefulWidget {
  final Set<String> excludeIds;
  final String? groupId;
  final GroupRepository repository;

  const _InviteMembersSheet({
    required this.excludeIds,
    required this.groupId,
    required this.repository,
  });

  @override
  State<_InviteMembersSheet> createState() => _InviteMembersSheetState();
}

class _InviteMembersSheetState extends State<_InviteMembersSheet> {
  String _query = '';
  Timer? _debounce;
  List<UserProfile> _results = [];
  final Map<String, UserProfile> _selected = {};
  bool _loading = false;
  bool _searched = false;
  String? _error;

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  void _onChanged(String value) {
    _query = value;
    _debounce?.cancel();
    if (value.trim().length < 3) {
      setState(() {
        _results = [];
        _searched = false;
        _loading = false;
        _error = null;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 400), _search);
  }

  Future<void> _search() async {
    final q = _query.trim();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await widget.repository.findInvitableUsers(
        widget.groupId,
        q,
      );
      if (!mounted || q != _query.trim()) return;
      setState(() {
        _results = [
          for (final row in rows)
            if (!widget.excludeIds.contains(row['user_id']))
              userProfileFromRow(row),
        ];
        _loading = false;
        _searched = true;
      });
    } on GroupException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    }
  }

  void _toggle(UserProfile person) {
    setState(() {
      if (_selected.remove(person.id) == null) _selected[person.id] = person;
    });
  }

  Widget _buildResults() {
    final hint = AppTypography.bodySmall.copyWith(color: AppColors.carla);
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_error != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Text(_error!, textAlign: TextAlign.center, style: hint),
      );
    }
    if (!_searched) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Text(
          'Type at least 3 letters of a username, or a full email address.',
          textAlign: TextAlign.center,
          style: hint,
        ),
      );
    }
    if (_results.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Text(
          'No people match your search.',
          textAlign: TextAlign.center,
          style: hint,
        ),
      );
    }
    return ListView.separated(
      shrinkWrap: true,
      itemCount: _results.length,
      separatorBuilder: (_, _) => const SizedBox(height: 9),
      itemBuilder: (_, index) {
        final person = _results[index];
        return InviteResultTile(
          person: person,
          isSelected: _selected.containsKey(person.id),
          onTap: () => _toggle(person),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return AppBottomSheet(
      title: 'Invite Members',
      showTitleMarker: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Search by username or exact email, then select people to invite.',
            style: AppTypography.bodySmall.copyWith(color: AppColors.slate),
          ),
          const _SheetDivider(),
          AppInputField(
            hint: 'Search username or email...',
            borderRadius: 15,
            onChanged: _onChanged,
            prefixIcon: const Icon(
              Iconsax.search_normal,
              size: 20,
              color: AppColors.secondaryDark,
            ),
          ),
          const SizedBox(height: 12),
          if (_searched && _error == null) ...[
            Align(
              alignment: Alignment.centerLeft,
              child: _ResultCountPill(count: _results.length),
            ),
            const SizedBox(height: 12),
          ],
          Flexible(child: _buildResults()),
          const _SheetDivider(spacing: 18),
          Row(
            children: [
              Expanded(
                child: AppButton(
                  text: 'Cancel',
                  variant: AppButtonVariant.secondary,
                  borderRadius: 16,
                  customHeight: 50,
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: AppButton(
                  text: 'Add',
                  borderRadius: 16,
                  customHeight: 50,
                  isDisabled: _selected.isEmpty,
                  onPressed: () =>
                      Navigator.of(context).pop(_selected.values.toList()),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ResultCountPill extends StatelessWidget {
  final int count;

  const _ResultCountPill({required this.count});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 25,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: AppColors.primaryNavy,
        borderRadius: BorderRadius.circular(12.5),
        border: Border.all(color: AppColors.secondaryDark),
      ),
      child: Text(
        count == 1 ? '1 result' : '$count results',
        style: AppTypography.badge.copyWith(
          color: AppColors.white,
          fontSize: 12,
          letterSpacing: 0,
        ),
      ),
    );
  }
}

/// One person in an invite search result. Tapping toggles the selection.
class InviteResultTile extends StatelessWidget {
  final UserProfile person;
  final bool isSelected;
  final VoidCallback onTap;

  const InviteResultTile({
    super.key,
    required this.person,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: isSelected,
      label: '${isSelected ? 'Deselect' : 'Select'} ${person.name}',
      container: true,
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          constraints: const BoxConstraints(minHeight: 67),
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
          decoration: BoxDecoration(
            color: isSelected ? AppColors.selectedRowBlue : AppColors.white,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: AppColors.secondaryDark, width: 2),
          ),
          child: Row(
            children: [
              AppAvatar.singleUser(size: 36),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      person.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.titleMedium.copyWith(
                        color: AppColors.secondaryDark,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      person.handle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.bodySmall.copyWith(
                        color: AppColors.secondaryDark,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                isSelected ? Icons.check_circle : Icons.add_circle,
                size: 24,
                color: isSelected
                    ? AppColors.primaryNavy
                    : AppColors.secondaryDark,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// =============================================================================
// 05.17 Share Group Code
// =============================================================================

/// Shows the group's current invite code (organizers only) and lets the
/// organizer generate a new one. Generating a new code stops the old one working.
Future<void> showShareGroupCodeSheet(
  BuildContext context, {
  required String groupId,
  GroupRepository? repository,
}) {
  return showAppBottomSheet<void>(
    context,
    builder: (_) => _ShareGroupCodeSheet(
      groupId: groupId,
      repository: repository ?? GroupRepository(),
    ),
  );
}

class _ShareGroupCodeSheet extends StatefulWidget {
  final String groupId;
  final GroupRepository repository;

  const _ShareGroupCodeSheet({required this.groupId, required this.repository});

  @override
  State<_ShareGroupCodeSheet> createState() => _ShareGroupCodeSheetState();
}

class _ShareGroupCodeSheetState extends State<_ShareGroupCodeSheet> {
  String? _code;
  DateTime? _expiresAt;
  bool _busy = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadCurrent();
  }

  Future<void> _loadCurrent() async {
    try {
      final current = await widget.repository.currentCode(widget.groupId);
      if (!mounted) return;
      setState(() {
        // Old 12-character codes can't be typed into the join sheet.
        if (current != null &&
            current.code.length == 5 &&
            current.expiresAt.isAfter(DateTime.now())) {
          _code = current.code;
          _expiresAt = current.expiresAt;
        }
        _busy = false;
      });
    } on GroupException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _busy = false;
      });
    }
  }

  Future<void> _generateNewCode() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final created = await widget.repository.rotateCode(widget.groupId);
      if (!mounted) return;
      setState(() {
        _code = created.code;
        _expiresAt = created.expiresAt;
        _busy = false;
      });
    } on GroupException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _busy = false;
      });
    }
  }

  Future<void> _copyCode() async {
    final code = _code;
    if (code == null) return;
    await Clipboard.setData(ClipboardData(text: code));
    if (!mounted) return;
    showAppToast(context, 'Group code $code copied');
  }

  String get _expiryText {
    final expires = _expiresAt;
    if (expires == null) return '';
    final days = expires.difference(DateTime.now()).inDays;
    if (days < 1) return 'Expires today';
    return days == 1 ? 'Expires in 1 day' : 'Expires in $days days';
  }

  @override
  Widget build(BuildContext context) {
    final code = _code;
    return AppBottomSheet(
      title: 'Share Group Code',
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _SheetDivider(spacing: 12),
            Text(
              'Your Group Code',
              style: AppTypography.titleMedium.copyWith(
                color: AppColors.secondaryDark,
              ),
            ),
            const SizedBox(height: 16),
            if (_busy && code == null)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (code == null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  'No active code yet. Generate one to invite people.',
                  textAlign: TextAlign.center,
                  style: AppTypography.bodySmall.copyWith(
                    color: AppColors.carla,
                  ),
                ),
              )
            else ...[
              Semantics(
                label: 'Group code ${code.split('').join(' ')}',
                child: ExcludeSemantics(
                  child: Row(
                    children: [
                      for (int i = 0; i < code.length; i++) ...[
                        if (i > 0) const SizedBox(width: 4),
                        Expanded(child: _CodeCell(code[i])),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                _expiryText,
                textAlign: TextAlign.center,
                style: AppTypography.bodySmall.copyWith(color: AppColors.slate),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: AppTypography.bodySmall.copyWith(
                  color: AppColors.semanticRed,
                ),
              ),
            ],
            const SizedBox(height: 28),
            AppButton(
              text: 'Copy Code',
              borderRadius: 16,
              customHeight: 46,
              isDisabled: code == null || _busy,
              iconLeading: const Icon(
                Iconsax.copy,
                size: 20,
                color: AppColors.white,
              ),
              onPressed: _copyCode,
            ),
            const SizedBox(height: 14),
            AppButton(
              text: code == null ? 'Generate Code' : 'Generate New Code',
              variant: AppButtonVariant.secondary,
              borderRadius: 16,
              customHeight: 46,
              isDisabled: _busy,
              iconLeading: const Icon(
                Iconsax.repeat,
                size: 20,
                color: AppColors.secondaryDark,
              ),
              onPressed: _generateNewCode,
            ),
            if (code != null) ...[
              const SizedBox(height: 10),
              Text(
                'Generating a new code stops the old one from working.',
                textAlign: TextAlign.center,
                style: AppTypography.bodySmall.copyWith(
                  color: AppColors.slate,
                  fontSize: 11.5,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CodeCell extends StatelessWidget {
  final String character;

  const _CodeCell(this.character);

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 66,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: AppColors.secondaryLight,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.secondaryDark, width: 2),
        boxShadow: const [
          BoxShadow(
            color: AppColors.secondaryDark,
            offset: Offset(0, 4),
            blurRadius: 0,
          ),
        ],
      ),
      child: Text(
        character,
        style: AppTypography.h1.copyWith(
          color: AppColors.secondaryDark,
          fontSize: 32,
        ),
      ),
    );
  }
}

// =============================================================================
// 05.08 Join a Group (enter invitation code)
// =============================================================================

/// Returns the 5-character code the user entered, or null if dismissed.
Future<String?> showJoinGroupSheet(BuildContext context) {
  return showAppBottomSheet<String>(
    context,
    builder: (_) => const _JoinGroupSheet(),
  );
}

class _JoinGroupSheet extends StatefulWidget {
  const _JoinGroupSheet();

  @override
  State<_JoinGroupSheet> createState() => _JoinGroupSheetState();
}

class _JoinGroupSheetState extends State<_JoinGroupSheet> {
  static const _codeLength = 5;

  final _controller = TextEditingController();
  final _focusNode = FocusNode();

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final code = _controller.text;

    return AppBottomSheet(
      title: 'Join a Group',
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _SheetDivider(spacing: 12),
            const SizedBox(height: 14),
            // One hidden field drives the five boxes, so typing, pasting and
            // backspace all behave like a normal text field.
            Stack(
              children: [
                Positioned.fill(
                  child: Opacity(
                    opacity: 0,
                    child: TextField(
                      controller: _controller,
                      focusNode: _focusNode,
                      autofocus: true,
                      maxLength: _codeLength,
                      showCursor: false,
                      enableInteractiveSelection: false,
                      textCapitalization: TextCapitalization.characters,
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(
                          RegExp('[A-Za-z0-9]'),
                        ),
                        TextInputFormatter.withFunction(
                          (_, value) =>
                              value.copyWith(text: value.text.toUpperCase()),
                        ),
                      ],
                      decoration: const InputDecoration(counterText: ''),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                ),
                Semantics(
                  textField: true,
                  label: 'Invitation code',
                  value: code.split('').join(' '),
                  excludeSemantics: true,
                  onTap: _focusNode.requestFocus,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _focusNode.requestFocus,
                    child: Row(
                      children: [
                        for (int i = 0; i < _codeLength; i++) ...[
                          if (i > 0) const SizedBox(width: 4),
                          Expanded(
                            child: _CodeCell(i < code.length ? code[i] : ''),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 26),
            AppButton(
              text: 'Join Group',
              borderRadius: 16,
              customHeight: 46,
              isDisabled: code.length < _codeLength,
              onPressed: () => Navigator.of(context).pop(code),
            ),
            const SizedBox(height: 14),
            AppButton(
              text: 'Cancel',
              variant: AppButtonVariant.secondary,
              borderRadius: 16,
              customHeight: 46,
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      ),
    );
  }
}

// =============================================================================
// 05.12 Join group success / 05.16 invalid code
// =============================================================================

/// Resolves to true for View Group, false for Back to Groups or dismiss.
Future<bool> showJoinSuccessSheet(
  BuildContext context, {
  required String groupName,
}) {
  return _showStatusSheet(
    context,
    icon: Icons.verified,
    iconColor: AppColors.primaryNavy,
    showSuccessAnimation: true,
    title: 'Successfully Joined!',
    message:
        "You've joined $groupName! You can now view the group's trips, "
        'plans, and activities.',
    confirmLabel: 'View Group',
    cancelLabel: 'Back to Groups',
  );
}

/// Resolves to true for View Group, false for Back to Groups or dismiss.
Future<bool> showAlreadyMemberSheet(
  BuildContext context, {
  required String groupName,
}) {
  return _showStatusSheet(
    context,
    icon: Iconsax.info_circle,
    iconColor: AppColors.primaryNavy,
    title: 'Already a Member',
    message: "You're already a member of $groupName.",
    confirmLabel: 'View Group',
    cancelLabel: 'Back to Groups',
  );
}

/// Resolves to true for Try Again, false for Cancel or dismiss.
/// Resolves to true for Try Again, false for Cancel or dismiss.
Future<bool> showInvalidCodeSheet(BuildContext context, {String? message}) {
  return _showStatusSheet(
    context,
    icon: Iconsax.warning_25,
    iconColor: AppColors.primaryOrange,
    title: 'Invalid Invitation Code',
    message:
        message ??
        'The code you entered is invalid or no longer active. Please check '
            'the code or ask the group organizer for a new one.',
    confirmLabel: 'Try Again',
    confirmVariant: AppButtonVariant.primaryOrange,
  );
}

Future<bool> showJoinCodeErrorSheet(
  BuildContext context, {
  required String message,
}) {
  return _showStatusSheet(
    context,
    icon: Iconsax.warning_25,
    iconColor: AppColors.primaryOrange,
    title: 'Unable to Join Group',
    message: message,
    confirmLabel: 'Try Again',
    confirmVariant: AppButtonVariant.primaryOrange,
  );
}

// =============================================================================
// 05.19 Delete Group confirmation
// =============================================================================

/// Resolves to true only when the organizer confirms deletion.
Future<bool> showDeleteGroupSheet(
  BuildContext context, {
  required String groupName,
}) {
  return _showDestructiveConfirmSheet(
    context,
    title: 'Delete Group',
    message:
        'Are you sure you want to delete "$groupName"? All trips, '
        'members, and availability in this group will be permanently '
        'removed. This action cannot be undone.',
    confirmLabel: 'Delete Group',
  );
}

// =============================================================================
// 05.15 Remove Group Member confirmation
// =============================================================================

/// Resolves to true only when the organizer confirms removal.
Future<bool> showRemoveMemberSheet(
  BuildContext context, {
  required String memberName,
}) {
  return _showDestructiveConfirmSheet(
    context,
    title: 'Remove Group Member',
    message:
        'Are you sure you want to remove $memberName from this group? '
        'They will lose access to all trips and plans shared with the group.',
    confirmLabel: 'Remove Member',
  );
}

Future<bool> showLeaveGroupSheet(
  BuildContext context, {
  required String groupName,
}) {
  return _showDestructiveConfirmSheet(
    context,
    title: 'Leave Group',
    message:
        'Are you sure you want to leave "$groupName"? You will also leave its trips. Any outstanding debts or receivables must be settled first. You can rejoin later with an active invitation code.',
    confirmLabel: 'Leave Group',
  );
}

String _obligationAmount(String currency, double amount) {
  final parts = amount.toStringAsFixed(2).split('.');
  final digits = parts.first.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => ',',
  );
  final decimals = parts.last == '00' ? '' : '.${parts.last}';
  return '${currency == 'PHP' ? '₱' : '$currency '}$digits$decimals';
}

Future<void> showGroupLeaveBlockedSheet(
  BuildContext context, {
  required List<GroupLeaveObligation> obligations,
}) async {
  final totals = <String, double>{};
  for (final item in obligations) {
    final key = '${item.isOwed ? 'owed' : 'receivable'}|${item.currency}';
    totals[key] = (totals[key] ?? 0) + item.amount;
  }
  await showAppBottomSheet<void>(
    context,
    builder: (_) => AppBottomSheet(
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Center(
              child: AppIcon(
                Iconsax.warning_25,
                size: 78,
                color: AppColors.primaryOrange,
              ),
            ),
            const SizedBox(height: 18),
            Text(
              "You can't leave this group yet",
              textAlign: TextAlign.center,
              style: AppTypography.h3.copyWith(
                color: AppColors.secondaryDark,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Settle your outstanding trip debts and receivables before leaving this group.',
              textAlign: TextAlign.center,
              style: AppTypography.bodySmall.copyWith(
                color: AppColors.secondaryDark,
              ),
            ),
            const SizedBox(height: 20),
            if (obligations.isEmpty)
              Text(
                'Your balances may have changed. Please try leaving again.',
                textAlign: TextAlign.center,
                style: AppTypography.bodySmall,
              )
            else
              Container(
                decoration: BoxDecoration(
                  border: Border.all(color: AppColors.secondaryDark),
                  borderRadius: BorderRadius.circular(12),
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      color: const Color(0xFFF1EFF9),
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        'UNSETTLED BY TRIP',
                        style: AppTypography.bodySmall.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    for (final item in obligations)
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: const BoxDecoration(
                          border: Border(
                            top: BorderSide(color: Color(0xFFD8D5E3)),
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: AppColors.primaryNavy,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Icon(
                                Icons.explore,
                                color: Colors.white,
                                size: 20,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.tripName,
                                    style: AppTypography.titleMedium.copyWith(
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  Text(
                                    '${item.expenseCount} unsettled ${item.expenseCount == 1 ? 'expense' : 'expenses'} · ${item.isOwed ? 'You owe' : 'Owed to you'}',
                                    style: AppTypography.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                            Text(
                              _obligationAmount(item.currency, item.amount),
                              style: AppTypography.titleMedium.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                    for (final entry in totals.entries)
                      Container(
                        color: const Color(0xFFF1EFF9),
                        padding: const EdgeInsets.all(12),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                entry.key.startsWith('owed|')
                                    ? 'Total you owe'
                                    : 'Total owed to you',
                                style: AppTypography.titleMedium,
                              ),
                            ),
                            Text(
                              _obligationAmount(
                                entry.key.split('|').last,
                                entry.value,
                              ),
                              style: AppTypography.titleMedium.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    ),
  );
}

/// Warning icon + title + message + destructive / Cancel actions.
Future<bool> _showDestructiveConfirmSheet(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
}) {
  return _showStatusSheet(
    context,
    icon: Iconsax.warning_25,
    iconColor: AppColors.primaryOrange,
    title: title,
    message: message,
    confirmLabel: confirmLabel,
    confirmVariant: AppButtonVariant.destructive,
  );
}

/// Big status icon + title + message + a primary and a secondary action.
/// Resolves to true only when the primary action is tapped.
Future<bool> _showStatusSheet(
  BuildContext context, {
  required IconData icon,
  required Color iconColor,
  bool showSuccessAnimation = false,
  required String title,
  required String message,
  required String confirmLabel,
  AppButtonVariant confirmVariant = AppButtonVariant.primaryNavy,
  String cancelLabel = 'Cancel',
}) async {
  final confirmed = await showAppBottomSheet<bool>(
    context,
    builder: (context) => AppBottomSheet(
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // AppIcon paints solid Iconsax glyphs as vector paths, so they
            // stay centered on Android (text shaping offsets them).
            Center(
              child: showSuccessAnimation
                  ? const SuccessAnimation(width: 190)
                  : AppIcon(icon, size: 78, color: iconColor),
            ),
            const SizedBox(height: 18),
            Text(
              title,
              textAlign: TextAlign.center,
              style: AppTypography.h3.copyWith(
                fontWeight: FontWeight.w800,
                color: AppColors.secondaryDark,
              ),
            ),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Text(
                message,
                textAlign: TextAlign.center,
                style: AppTypography.bodySmall.copyWith(
                  color: AppColors.slate,
                  fontSize: 12.5,
                ),
              ),
            ),
            const SizedBox(height: 24),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                children: [
                  AppButton(
                    text: confirmLabel,
                    variant: confirmVariant,
                    borderRadius: 16,
                    customHeight: 50,
                    onPressed: () => Navigator.of(context).pop(true),
                  ),
                  const SizedBox(height: 14),
                  AppButton(
                    text: cancelLabel,
                    variant: AppButtonVariant.secondary,
                    borderRadius: 16,
                    customHeight: 50,
                    onPressed: () => Navigator.of(context).pop(false),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
  return confirmed ?? false;
}

// =============================================================================

class _SheetDivider extends StatelessWidget {
  final double spacing;

  const _SheetDivider({this.spacing = 14});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: spacing),
      child: Container(height: 1, color: AppColors.ann),
    );
  }
}
