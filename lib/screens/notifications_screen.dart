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
import '../models/notification_models.dart';
import '../core/constants/app_colors.dart';
import '../core/theme/slide_page_route.dart';
import 'group_invitation_screen.dart';
import 'trip_invitation_screen.dart';

/// Notifications Screen matching Figma `04.01 · Notifications — all activity`
/// and `04.02 · Notifications — invitation list`.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key, this.initialTabIndex = 0});

  /// 0 = Activity, 1 = Invitations
  final int initialTabIndex;

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  bool _refreshing = false;

  late int _activeTabIndex = widget.initialTabIndex;
  ActivityFilterState _activityFilter = ActivityFilterState.defaults;
  InvitationFilterState _invitationFilter = InvitationFilterState.defaults;

  late final List<ActivityNotificationItem> _notifications = [
    ActivityNotificationItem(
      id: '1',
      title: 'New expense added',
      description:
          'Mika added ₱1,200 for transportation to your Bohol Getaway.',
      timestamp: '2 hours ago',
      icon: Iconsax.wallet_25,
      isUnread: true,
      category: ActivityCategory.expenseUpdates,
      createdAt: DateTime(2026, 11, 27, 0, 0),
    ),
    ActivityNotificationItem(
      id: '2',
      title: 'Trip details updated',
      description:
          'The meeting time for your Cebu City Food Crawl has changed to 9:00 AM.',
      timestamp: 'Yesterday',
      icon: Iconsax.calendar5,
      isUnread: false,
      category: ActivityCategory.tripUpdates,
      createdAt: DateTime(2026, 11, 26, 12, 0),
    ),
  ];

  late final List<InvitationItem> _invitations = [
    InvitationItem(
      id: 'inv_1',
      title: 'Weekend Wanderers',
      inviterName: 'Louielyn Abella',
      inviterHandle: '@louielyn.abella',
      organizerName: 'Louielyn Abella',
      timestamp: '5 minutes ago',
      type: InvitationType.group,
      status: InvitationStatus.pending,
      summary:
          'A crew of weekend explorers planning spontaneous getaways, beach hops, and food crawls around Cebu and nearby islands.',
      memberCount: 8,
      plannedTripsCount: 2,
      memberNames: const [
        'Louielyn Abella',
        'Hannah S. Labandero',
        'Mika Santos',
        'Rico Tan',
        'Carla Reyes',
        'Jude Lim',
      ],
    ),
    InvitationItem(
      id: 'inv_2',
      title: 'Bantayan Trip',
      inviterName: 'Hannah S. Labandero',
      inviterHandle: '@hannah.labandero',
      organizerName: 'Hannah S. Labandero',
      timestamp: '10 minutes ago',
      type: InvitationType.trip,
      status: InvitationStatus.pending,
      summary:
          'Get ready to explore, make memories, and enjoy the adventure together.',
      location: 'Bantayan Island, Cebu',
      dateRange: 'June 8 - June 10',
      groupName: 'Weekend Wanderers (8 going)',
      estimatedBudget: '₱4,500 / person',
      tripId: 'bantayan-trip',
    ),
    InvitationItem(
      id: 'inv_3',
      title: 'Bantayan Trip',
      inviterName: 'Hannah S. Labandero',
      inviterHandle: '@hannah.labandero',
      organizerName: 'Hannah S. Labandero',
      timestamp: '20 minutes ago',
      type: InvitationType.trip,
      status: InvitationStatus.accepted,
      summary:
          'Get ready to explore, make memories, and enjoy the adventure together.',
      location: 'Bantayan Island, Cebu',
      dateRange: 'June 8 - June 10',
      groupName: 'Weekend Wanderers (8 going)',
      estimatedBudget: '₱4,500 / person',
      tripId: 'bantayan-trip',
    ),
    InvitationItem(
      id: 'inv_4',
      title: 'Bantayan Trip',
      inviterName: 'Hannah S. Labandero',
      inviterHandle: '@hannah.labandero',
      organizerName: 'Hannah S. Labandero',
      timestamp: '20 minutes ago',
      type: InvitationType.trip,
      status: InvitationStatus.declined,
      summary:
          'Get ready to explore, make memories, and enjoy the adventure together.',
      location: 'Bantayan Island, Cebu',
      dateRange: 'June 8 - June 10',
      groupName: 'Weekend Wanderers (8 going)',
      estimatedBudget: '₱4,500 / person',
    ),
  ];

  /// Opening a notification marks it read. It never goes back to unread.
  void _onTapNotification(String id) {
    final notif = _notifications.firstWhere((n) => n.id == id);
    if (!notif.isUnread) return;
    setState(() => notif.isUnread = false);
  }

  // Notifications are sample data for now; this only shows the refresh and
  // skeleton states until a real fetch replaces it.
  Future<void> _refresh() async {
    setState(() => _refreshing = true);
    await Future<void>.delayed(const Duration(milliseconds: 600));
    if (mounted) setState(() => _refreshing = false);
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
    final Widget destination = invitation.type == InvitationType.group
        ? GroupInvitationScreen(
            invitation: invitation,
            onRespond: (newStatus) {
              setState(() {
                invitation.status = newStatus;
              });
            },
          )
        : TripInvitationScreen(
            invitation: invitation,
            onRespond: (newStatus) {
              setState(() {
                invitation.status = newStatus;
              });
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
    final filteredNotifications = _notifications.where((notif) {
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

        if (filteredNotifications.isEmpty)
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
          ...filteredNotifications.map((notif) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: NotificationTile(
                title: notif.title,
                description: notif.description,
                timestamp: notif.timestamp,
                icon: notif.icon,
                isUnread: notif.isUnread,
                onTap: () => _onTapNotification(notif.id),
              ),
            );
          }),
      ],
    );
  }

  Widget _buildInvitationsTabContent() {
    final filteredInvitations = _invitations.where((inv) {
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

        if (filteredInvitations.isEmpty)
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
