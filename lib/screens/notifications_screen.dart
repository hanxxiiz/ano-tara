import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';

import '../components/invitation_filter.dart';
import '../components/invitation_tile.dart';
import '../components/atoms/app_skeleton.dart';
import '../components/molecules/app_empty_state.dart';
import '../components/molecules/app_segmented_tabs.dart';
import '../components/notification_filter_modals.dart';
import '../components/notification_tile.dart';
import '../components/organisms/app_top_bar.dart';
import '../core/constants/app_typography.dart';
import '../core/theme/smooth_page_route.dart';
import '../features/groups/presentation/widgets/data/group_exceptions.dart';
import '../features/groups/presentation/widgets/data/group_mappers.dart';
import '../features/groups/presentation/widgets/data/group_repository.dart';
import '../models/notification_models.dart';
import '../models/trip_participant.dart';
import '../core/constants/app_colors.dart';
import '../core/theme/slide_page_route.dart';
import '../features/trips/data/trip_mappers.dart';
import '../features/trips/data/trip_repository.dart';
import '../screens/view_trip_members_screen.dart';
import 'group_invitation_screen.dart';
import 'groups/group_details_screen.dart';
import 'trip_invitation_screen.dart';

/// Notifications Screen matching Figma `04.01 · Notifications — all activity`
/// and `04.02 · Notifications — invitation list`.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({
    super.key,
    this.initialTabIndex = 0,
    this.groupRepository,
  });

  /// 0 = Activity, 1 = Invitations
  final int initialTabIndex;
  final GroupRepository? groupRepository;

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  bool _refreshing = false;

  late int _activeTabIndex = widget.initialTabIndex;
  ActivityFilterState _activityFilter = ActivityFilterState.defaults;
  InvitationFilterState _invitationFilter = InvitationFilterState.defaults;

  late final GroupRepository _groupRepo =
      widget.groupRepository ?? GroupRepository();
  final TripRepository _tripRepo = TripRepository.instance;

  // ---- Real data (from Supabase) ----
  List<InvitationItem> _groupInvitations = [];
  List<InvitationItem> _tripInvitations = [];
  Map<String, String> _groupIdByInvitation = {}; // invitation id -> group id
  final Set<String> _readNotificationIds = {};
  bool _loadingInvitations = true;
  String? _invitationsError;
  String? _activityError;
  List<ActivityNotificationItem> _serverNotifications = [];

  List<ActivityNotificationItem> get _allNotifications => _serverNotifications;

  List<InvitationItem> get _allInvitations => [
    ..._groupInvitations,
    ..._tripInvitations,
  ];

  @override
  void initState() {
    super.initState();
    _loadInvitations();
    _loadActivity();
  }

  Future<void> _loadInvitations() async {
    setState(() {
      _loadingInvitations = true;
      _invitationsError = null;
    });
    try {
      final (groupRows, tripRows) = await (
        _groupRepo.myPendingInvitations(),
        _tripRepo.myInvitations(),
      ).wait;
      if (!mounted) return;
      setState(() {
        _groupInvitations = [
          for (final row in groupRows) groupInvitationFromRow(row),
        ];
        _tripInvitations = [
          for (final row in tripRows) tripInvitationFromRow(row),
        ];
        _groupIdByInvitation = {
          for (final row in groupRows)
            row['invitation_id'] as String: row['group_id'] as String,
        };
        _loadingInvitations = false;
      });
    } catch (e) {
      debugPrint('Loading invitations failed: $e');
      if (!mounted) return;
      setState(() {
        _invitationsError = e is GroupException
            ? e.message
            : 'Couldn\'t load invitations.';
        _loadingInvitations = false;
      });
    }
  }

  Future<void> _loadActivity() async {
    try {
      final (groupRows, tripRows) = await (
        _groupRepo.myGroupResponseNotifications(),
        _tripRepo.responseNotifications(),
      ).wait;
      if (!mounted) return;
      setState(() {
        _serverNotifications = [
          for (final row in groupRows) groupResponseNotificationFromRow(row),
          for (final row in tripRows) tripResponseNotificationFromRow(row),
        ];
        for (final notification in _serverNotifications) {
          if (_readNotificationIds.contains(notification.id)) {
            notification.isUnread = false;
          }
        }
        _activityError = null;
      });
    } catch (e) {
      debugPrint('Loading activity notifications failed: $e');
      if (mounted) {
        setState(() => _activityError = 'Could not load notifications.');
      }
    }
  }

  Future<void> _onTapNotification(String id) async {
    final notif = _allNotifications.firstWhere((n) => n.id == id);
    if (notif.isUnread) {
      setState(() {
        _readNotificationIds.add(id);
        notif.isUnread = false;
      });
      try {
        if (notif.relatedType == InvitationType.trip) {
          await _tripRepo.markNotificationRead(id);
        } else {
          await _groupRepo.markNotificationRead(id);
        }
      } catch (error) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Could not save notification as read: $error'),
            ),
          );
        }
      }
    }

    if (notif.title.toLowerCase().contains('accepted') &&
        notif.relatedType != null &&
        notif.relatedId != null) {
      await _openAcceptedInvitation(notif);
    }
  }

  Future<void> _openAcceptedInvitation(
    ActivityNotificationItem notification,
  ) async {
    try {
      if (notification.relatedType == InvitationType.group) {
        final group = groupDetailsFrom(
          await _groupRepo.loadGroup(notification.relatedId!),
        );
        if (!mounted) return;
        Navigator.of(context).push(
          SmoothPageRoute<void>(
            page: GroupDetailsScreen(
              group: group,
              initialTab: GroupTab.members,
            ),
          ),
        );
        return;
      }

      final trip = await _tripRepo.loadTrip(notification.relatedId!);
      if (!mounted) return;
      final participants = [
        for (final (index, member) in trip.members.indexed)
          TripParticipant(
            id: member.userId.isNotEmpty ? member.userId : '${trip.id}:$index',
            name: member.name,
            username: member.username,
            status: switch (member.response) {
              'going' => TripResponseStatus.going,
              'not_going' => TripResponseStatus.notGoing,
              _ =>
                member.isOrganizer
                    ? TripResponseStatus.going
                    : TripResponseStatus.pending,
            },
            isOrganizer: member.isOrganizer,
          ),
      ];
      Navigator.of(context).push(
        SlidePageRoute<void>(
          page: ViewTripMembersScreen(
            tripId: trip.id,
            initialParticipants: participants,
            isOrganizer: trip.isOrganizer,
            canInvite:
                trip.isOrganizer &&
                (trip.status == TripStatus.upcoming ||
                    trip.status == TripStatus.ongoing),
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not open the invitation details: $error'),
        ),
      );
    }
  }

  Future<void> _refresh() async {
    setState(() => _refreshing = true);
    await Future.wait([_loadInvitations(), _loadActivity()]);
    if (mounted) setState(() => _refreshing = false);
  }

  Map<String, List<ActivityNotificationItem>> _groupByDate(
    List<ActivityNotificationItem> notifications,
  ) {
    final grouped = <String, List<ActivityNotificationItem>>{};
    for (final notification in notifications) {
      grouped
          .putIfAbsent(_dateSectionLabel(notification.createdAt), () => [])
          .add(notification);
    }
    return grouped;
  }

  String _dateSectionLabel(DateTime value) {
    final date = value.toLocal();
    final day = DateTime(date.year, date.month, date.day);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final daysAgo = today.difference(day).inDays;

    if (daysAgo <= 0) {
      return day.isAfter(today)
          ? MaterialLocalizations.of(context).formatShortDate(day)
          : 'Today';
    }
    if (daysAgo == 1) return 'Yesterday';
    if (daysAgo <= 7) return 'Last week';
    if (daysAgo <= 31) return 'Last month';
    return MaterialLocalizations.of(context).formatMonthYear(day);
  }

  Future<void> _openActivityFilterModal() async {
    final result = await showActivityFilterModal(
      context,
      initialState: _activityFilter,
    );
    if (result != null && mounted) {
      setState(() => _activityFilter = result);
    }
  }

  Future<void> _openInvitationFilterModal() async {
    final result = await showInvitationFilterModal(
      context,
      initialState: _invitationFilter,
    );
    if (result != null && mounted) {
      setState(() => _invitationFilter = result);
    }
  }

  void _openInvitation(InvitationItem invitation) {
    final groupId = _groupIdByInvitation[invitation.id];
    final Widget destination = invitation.type == InvitationType.group
        ? GroupInvitationScreen(
            invitation: invitation,
            submit: (decision) async {
              final accept = decision == InvitationStatus.accepted;
              final result = await _groupRepo.respondToInvitation(
                invitation.id,
                accept: accept,
              );
              if (result != (accept ? 'accepted' : 'declined')) {
                throw GroupException(
                  'This invitation is no longer available ($result).',
                );
              }
            },
            onViewGroup: groupId == null
                ? null
                : (resultContext) async {
                    try {
                      final details = groupDetailsFrom(
                        await _groupRepo.loadGroup(groupId),
                      );
                      if (!resultContext.mounted) return;
                      Navigator.of(resultContext).pushReplacement(
                        SmoothPageRoute(
                          page: GroupDetailsScreen(group: details),
                        ),
                      );
                    } catch (_) {
                      if (!resultContext.mounted) return;
                      ScaffoldMessenger.of(resultContext).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Couldn\'t open the group. Try the Groups tab.',
                          ),
                        ),
                      );
                    }
                  },
            onRespond: (newStatus) {
              setState(() {
                invitation.status = newStatus;
              });
              _loadInvitations();
            },
          )
        : TripInvitationScreen(
            invitation: invitation,
            onRespond: (newStatus) async {
              final accepted = newStatus == InvitationStatus.accepted;
              final result = await _tripRepo.respondToInvitation(
                invitation.id,
                accept: accepted,
              );
              if (result != (accepted ? 'accepted' : 'declined')) {
                throw StateError('This invitation is no longer available.');
              }
              if (!mounted) return;
              setState(() => invitation.status = newStatus);
              await _loadInvitations();
            },
          );

    Navigator.of(context).push(SlidePageRoute(page: destination));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: const AppTopBar(title: 'Notifications'),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: RefreshIndicator(
                color: AppColors.primaryNavy,
                onRefresh: _refresh,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 15,
                    vertical: 16,
                  ),
                  children: [
                    // Segmented Tabs (Activity | Invitations)
                    AppSegmentedTabs<int>(
                      tabs: const [0, 1],
                      selectedTab: _activeTabIndex,
                      labelBuilder: (tab) =>
                          tab == 0 ? 'Activity' : 'Invitations',
                      onTabChanged: (tab) =>
                          setState(() => _activeTabIndex = tab),
                    ),
                    const SizedBox(height: 16),

                    if (_refreshing)
                      const AppSkeleton(
                        label: 'Loading notifications',
                        child: Column(
                          children: [
                            AppSkeletonListCard(),
                            SizedBox(height: 14),
                            AppSkeletonListCard(),
                            SizedBox(height: 14),
                            AppSkeletonListCard(),
                          ],
                        ),
                      )
                    else if (_activeTabIndex == 0)
                      _buildActivityTabContent()
                    else
                      _buildInvitationsTabContent(),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActivityTabContent() {
    final filteredNotifications = _allNotifications.where((notif) {
      // Read Status filter
      switch (_activityFilter.readStatus) {
        case 'Unread':
          if (!notif.isUnread) return false;
          break;
        case 'Read':
          if (notif.isUnread) return false;
          break;
        case 'All Notifications':
        default:
          break;
      }

      // Activity Type filter
      if (_activityFilter.activityType != 'All Activities' &&
          notif.category.label != _activityFilter.activityType) {
        return false;
      }

      return true;
    }).toList();

    // Sort By
    filteredNotifications.sort((a, b) {
      if (_activityFilter.sortBy == 'Oldest First') {
        return a.createdAt.compareTo(b.createdAt);
      }
      return b.createdAt.compareTo(a.createdAt);
    });

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            InvitationFilter(
              key: const Key('activity_filter'),
              hasActiveFilters: !_activityFilter.isDefault,
              onTap: _openActivityFilterModal,
            ),
          ],
        ),
        const SizedBox(height: 16),

        if (_activityError != null)
          AppEmptyState(
            icon: Iconsax.notification_bing5,
            title: _activityError!,
            message: 'Pull down to try again.',
          )
        else if (filteredNotifications.isEmpty)
          AppEmptyState(
            icon: Iconsax.notification_bing5,
            title: _activityFilter.isDefault
                ? 'All quiet on the road'
                : 'Nothing matches those filters',
            message: _activityFilter.isDefault
                ? 'Trip updates and new expenses will land here once your crew gets moving.'
                : 'Try loosening the filters to see more of your trip updates.',
          )
        else
          for (final section in _groupByDate(
            filteredNotifications,
          ).entries) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                section.key,
                style: AppTypography.titleMedium.copyWith(
                  color: AppColors.carla,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            for (final notif in section.value)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: NotificationTile(
                  title: notif.title,
                  description: notif.description,
                  timestamp: notif.timestamp,
                  icon: notif.icon,
                  isUnread: notif.isUnread,
                  onTap: () => _onTapNotification(notif.id),
                ),
              ),
          ],
      ],
    );
  }

  Widget _buildInvitationsTabContent() {
    final filteredInvitations = _allInvitations.where((inv) {
      // Invitation Status filter
      if (_invitationFilter.status != 'All Statuses' &&
          inv.status.label.toLowerCase() !=
              _invitationFilter.status.toLowerCase()) {
        return false;
      }

      // Invitation Type filter
      if (_invitationFilter.type == 'Group Invitations' &&
          inv.type != InvitationType.group) {
        return false;
      }
      if (_invitationFilter.type == 'Trip Invitations' &&
          inv.type != InvitationType.trip) {
        return false;
      }

      return true;
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Right-aligned Filter matching Figma 04.02
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            InvitationFilter(
              key: const Key('invitation_filter'),
              hasActiveFilters: !_invitationFilter.isDefault,
              onTap: _openInvitationFilterModal,
            ),
          ],
        ),
        const SizedBox(height: 16),

        if (_loadingInvitations)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 32),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_invitationsError != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 32),
            child: Center(child: Text(_invitationsError!)),
          )
        else if (filteredInvitations.isEmpty)
          AppEmptyState(
            icon: Iconsax.sms_tracking5,
            title: _invitationFilter.isDefault
                ? 'No invites in your bag yet'
                : 'No invites match those filters',
            message: _invitationFilter.isDefault
                ? 'When a friend asks you to join a group or trip, it will show up here.'
                : 'Try a different status or type to find your invites.',
          )
        else
          ...filteredInvitations.map((inv) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: InvitationTile(
                title: inv.title,
                description: inv.cardDescription,
                timestamp: inv.timestamp,
                status: inv.status.label,
                onTap: () => _openInvitation(inv),
              ),
            );
          }),
      ],
    );
  }
}
