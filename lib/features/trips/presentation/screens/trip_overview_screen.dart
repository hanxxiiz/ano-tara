import 'dart:async';

import 'package:flutter/material.dart';
import 'package:anotara/components/molecules/app_toast.dart';
import 'package:iconsax/iconsax.dart';
import '../../../../app_routes.dart';
import '../../../../components/atoms/app_button.dart';
import '../../../../components/molecules/app_description_card.dart';
import '../../../../components/organisms/app_bottom_navigation.dart';
import '../../../../components/organisms/app_main_top_bar.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_typography.dart';
import '../../../../models/trip_participant.dart';
import '../../../../screens/view_trip_members_screen.dart';
import '../../../itinerary/presentation/screens/itinerary_screen.dart';
import '../../data/trip_detail_data.dart';
import '../../data/trip_repository.dart';
import '../widgets/trip_actions_sheet.dart';
import '../widgets/trip_attempt.dart';
import '../widgets/trip_form_widgets.dart' show parseTripDate;
import '../widgets/trip_map_banner.dart';
import '../widgets/trip_member_avatars.dart';
import '../widgets/trip_group_pill.dart';
import 'edit_trip_screen.dart';
import 'cancelled_trip_screen.dart';
import 'completed_trip_screen.dart';
import 'trip_expenses_screen.dart';
import 'trip_map_screen.dart';

/// Organizer Trip Overview screen matching Figma 07.02:
/// - Hero trip card with map banner, status pill, organizer-only actions menu,
///   destination, member avatars, and ABOUT THIS TRIP box
/// - 2x2 quick cards: Itinerary, Expenses, Members, Map
/// - Day X of Y progress card with weather badge, segmented yellow bar, day selector, and date range
/// - Happening Now and Up Next activity cards
class TripOverviewScreen extends StatefulWidget {
  final String tripId;
  final DateTime Function()? now;
  final Future<void> Function(String tripId)? leaveTrip;
  final String? groupId;

  const TripOverviewScreen({
    super.key,
    required this.tripId,
    this.now,
    this.leaveTrip,
    this.groupId,
  });

  @override
  State<TripOverviewScreen> createState() => _TripOverviewScreenState();
}

class _TripOverviewScreenState extends State<TripOverviewScreen> {
  bool _leaving = false;
  TripModel? _groupOnlyTrip;
  bool _loading = false;
  final _repo = TripRepository.instance;
  @override
  void initState() {
    super.initState();
    if (isSupabaseInitialized()) {
      _loadTrip();
    }
  }

  Future<void> _loadTrip() async {
    if (_loading) return;
    setState(() => _loading = true);
    await _attempt(() async {
      final groupId = widget.groupId;
      if (groupId == null) {
        await _repo.loadTrip(widget.tripId);
      } else {
        final result = await _repo.loadTripFromGroup(widget.tripId, groupId);
        if (mounted) {
          setState(
            () => _groupOnlyTrip = result.groupOnly ? result.trip : null,
          );
        }
      }
    });
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _openTripActions(TripModel trip) async {
    if (!trip.isOrganizer) return;

    final choice = await TripActionsSheet.show(context);
    if (!mounted || choice == null) return;

    switch (choice) {
      case TripActionChoice.edit:
        final updated = await Navigator.of(context).push<TripModel>(
          MaterialPageRoute(builder: (_) => EditTripScreen(trip: trip)),
        );
        if (updated != null && mounted) {
          showAppToast(context, 'Trip updated.');
        }
        break;

      case TripActionChoice.cancel:
        final reason = await CancelTripDialog.show(context);
        if (reason != null && mounted) {
          final ok = await _attempt(
            () => TripRepository.instance.cancelTrip(trip.id, reason: reason),
          );
          if (!ok || !mounted) return;
          showAppToast(
            context,
            'Trip cancelled. Participants have been notified.',
          );
        }
        break;

      case TripActionChoice.delete:
        final confirmed = await DeleteTripDialog.show(context);
        if (confirmed && mounted) {
          final ok = await _attempt(
            () => TripRepository.instance.deleteTrip(trip.id),
          );
          if (!ok || !mounted) return;
          Navigator.of(context).pop();
          showAppToast(context, 'Trip permanently deleted.');
        }
        break;
    }
  }

  Future<bool> _attempt(Future<void> Function() action) =>
      attemptTripAction(context, action);

  Future<void> _leaveTrip(TripModel trip) async {
    if (trip.isOrganizer || trip.myResponse == null || _leaving) return;
    final confirmed = await LeaveTripDialog.show(context, tripName: trip.name);
    if (!mounted || !confirmed || _leaving) return;
    setState(() => _leaving = true);
    try {
      final leave = widget.leaveTrip ?? TripRepository.instance.leaveTrip;
      await leave(trip.id);
      if (!mounted) return;
      showAppToast(
        context,
        'You left ${trip.name}',
        type: AppToastType.success,
      );
      Navigator.of(context).maybePop();
    } on TripException catch (e) {
      if (mounted) showAppToast(context, e.message, type: AppToastType.error);
    } catch (_) {
      if (mounted)
        showAppToast(
          context,
          'Could not leave the trip. Please try again.',
          type: AppToastType.error,
        );
    } finally {
      if (mounted) setState(() => _leaving = false);
    }
  }

  void _openItinerary(TripModel trip, int day) {
    final start =
        trip.startsAt ??
        parseTripDate(trip.startDate, fallbackYear: trip.sortDate.year) ??
        trip.sortDate;

    var end =
        trip.endsAt ?? parseTripDate(trip.endDate, fallbackYear: start.year);
    if (end != null && end.isBefore(start) && !trip.endDate.contains(',')) {
      end = parseTripDate(trip.endDate, fallbackYear: start.year + 1);
    }
    final dateCount = end == null
        ? 1
        : DateTime.utc(end.year, end.month, end.day)
                  .difference(DateTime.utc(start.year, start.month, start.day))
                  .inDays +
              1;
    final dayCount = [
      1,
      trip.days.length,
      dateCount,
      for (final entry in TripRepository.instance.itineraryItemsForTrip(
        trip.id,
      ))
        entry.dayNumber,
    ].reduce((a, b) => a > b ? a : b);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ItineraryScreen(
          tripId: trip.id,
          destination: trip.destination,
          canManage: trip.isOrganizer,
          initialDay: day,
          tripDays: [
            for (var i = 0; i < dayCount; i++)
              DateTime(start.year, start.month, start.day + i),
          ],
        ),
      ),
    );
  }

  void _openExpenses(TripModel trip, int day) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            TripExpensesScreen(trip: tripDetailData(trip), initialDay: day),
      ),
    );
  }

  void _openMap(TripModel trip) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TripMapScreen(
          trip: tripDetailData(trip),
          locationSharingAvailable: true,
        ),
      ),
    );
  }

  void _openMembers(TripModel trip) {
    final participants = [
      for (final (index, member) in trip.members.indexed)
        _tripParticipant(trip.id, index, member),
    ];
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ViewTripMembersScreen(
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
  }

  TripParticipant _tripParticipant(
    String tripId,
    int index,
    TripMemberModel member,
  ) {
    final isOrganizer = member.isOrganizer;
    return TripParticipant(
      id: member.userId.isNotEmpty ? member.userId : '$tripId:$index',
      name: member.name,
      username: member.username,
      status: switch (member.response) {
        'going' => TripResponseStatus.going,
        'not_going' => TripResponseStatus.notGoing,
        _ =>
          isOrganizer ? TripResponseStatus.going : TripResponseStatus.pending,
      },
      isOrganizer: isOrganizer,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<TripModel>>(
      valueListenable: _repo.tripsNotifier,
      builder: (context, trips, _) {
        final trip = _groupOnlyTrip ?? _repo.getTripById(widget.tripId);
        final groupOnly = _groupOnlyTrip != null;
        if (trip == null) {
          return Scaffold(
            backgroundColor: AppColors.white,
            appBar: AppMainTopBar(
              showBackButton: true,
              onBackPressed: () => Navigator.of(context).pop(),
            ),
            body: Center(
              child: _loading
                  ? const CircularProgressIndicator()
                  : const Text('Trip not found.'),
            ),
          );
        }

        final repository = _repo;
        if (!groupOnly && trip.status == TripStatus.completed) {
          return CompletedTripScreen(
            trip: tripDetailData(trip),
            canManage: trip.isOrganizer,
            showBackButton: widget.groupId != null,
            onDelete: () => _attempt(() => repository.deleteTrip(trip.id)),
          );
        }
        if (!groupOnly && trip.status == TripStatus.cancelled) {
          return CancelledTripScreen(
            trip: tripDetailData(trip),
            canManage: trip.isOrganizer,
            showBackButton: widget.groupId != null,
            onDelete: () => _attempt(() => repository.deleteTrip(trip.id)),
            onReasonChanged: (reason) =>
                _attempt(() => repository.cancelTrip(trip.id, reason: reason)),
          );
        }

        final days = trip.days.isNotEmpty
            ? trip.days
            : [
                TripDaySchedule(dayNumber: 1, dateLabel: trip.startDate),
                TripDaySchedule(dayNumber: 2, dateLabel: trip.endDate),
              ];

        final activeDay = trip.currentDay.clamp(1, days.length);

        final dayItems = trip.itineraryItems
            .where((item) => item.dayNumber == activeDay)
            .toList();
        final fallbackItems = dayItems.isNotEmpty
            ? dayItems
            : trip.itineraryItems;

        final ItineraryItemModel? happeningNow = fallbackItems.isNotEmpty
            ? fallbackItems.first
            : null;
        final ItineraryItemModel? upNext = fallbackItems.length > 1
            ? fallbackItems[1]
            : null;

        return Scaffold(
          backgroundColor: AppColors.white,
          appBar: AppMainTopBar(
            showBackButton: widget.groupId != null,
            onBackPressed: () => Navigator.of(context).pop(),
            onNotificationTap: () =>
                Navigator.of(context).pushNamed(AppRoutes.notifications),
          ),
          body: Column(
            children: [
              Expanded(
                child: RefreshIndicator(
                  color: AppColors.primaryNavy,
                  onRefresh: _loadTrip,
                  child: SingleChildScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // 1. HERO TRIP CARD
                        _HeroTripCard(
                          trip: trip,
                          onActionsTap: !groupOnly && trip.isOrganizer
                              ? () => _openTripActions(trip)
                              : null,
                          onLeaveTap:
                              !groupOnly &&
                                  !trip.isOrganizer &&
                                  trip.myResponse != null &&
                                  !_leaving
                              ? () => _leaveTrip(trip)
                              : null,
                        ),
                        if (!groupOnly &&
                            !trip.isOrganizer &&
                            trip.myResponse != null) ...[
                          const SizedBox(height: 14),
                          _RsvpCard(
                            response: trip.myResponse!,
                            onSelect: (going) => _attempt(
                              () => repository.setRsvp(trip.id, going: going),
                            ),
                          ),
                        ],
                        const SizedBox(height: 18),
                        if (groupOnly) ...[
                          AppDescriptionCard(
                            label: 'TRIP DATES',
                            description: trip.fullDateRange,
                          ),
                          const SizedBox(height: 14),
                          const Text(
                            'Itinerary, expenses, members, and map are available to trip participants.',
                          ),
                        ] else ...[
                          // 2. 2x2 QUICK FEATURE CARDS (Itinerary, Expenses, Members, Map)
                          Row(
                            children: [
                              Expanded(
                                child: _QuickFeatureCard(
                                  title: 'Itinerary',
                                  subtitle: trip.isOrganizer
                                      ? 'View and\nmanage plans.'
                                      : 'View trip\nplans.',
                                  icon: Iconsax.calendar_add5,
                                  iconBg: AppColors.primaryNavy,
                                  cardBg: AppColors.white,
                                  onTap: () => _openItinerary(trip, activeDay),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: _QuickFeatureCard(
                                  title: 'Expenses',
                                  subtitle: 'Track and split\ncosts.',
                                  icon: Iconsax.empty_wallet5,
                                  iconBg: AppColors.primaryOrange,
                                  cardBg: AppColors.white,
                                  onTap: () => _openExpenses(trip, activeDay),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: _QuickFeatureCard(
                                  title: 'Members',
                                  subtitle: 'See your\ntravel buddies.',
                                  icon: Iconsax.profile_2user5,
                                  iconBg: AppColors.semanticYellow,
                                  cardBg: AppColors.white,
                                  onTap: () => _openMembers(trip),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: _QuickFeatureCard(
                                  title: 'Map',
                                  subtitle: 'Keep everyone\nin sight.',
                                  icon: Iconsax.map_15,
                                  iconBg: AppColors.primaryNavy,
                                  cardBg: AppColors.white,
                                  onTap: () => _openMap(trip),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 20),

                          // 3. DAY X OF Y PROGRESS CARD
                          if (trip.status == TripStatus.upcoming)
                            _UpcomingTripCard(
                              key: ValueKey(trip.id),
                              startsAt: trip.countdownStartAt,
                              fullDateRange: trip.fullDateRange,
                              totalDays: trip.days.isNotEmpty
                                  ? trip.days.length
                                  : null,
                              now: widget.now ?? DateTime.now,
                              onReachedStart: _loadTrip,
                            )
                          else
                            _DayProgressCard(
                              key: ValueKey('trip-progress-${trip.id}'),
                              currentDay: activeDay,
                              days: days,
                              fullDateRange: trip.fullDateRange,
                            ),
                          if (trip.status != TripStatus.upcoming) ...[
                            const SizedBox(height: 22),

                            // 4. HAPPENING NOW
                            Text(
                              'Happening Now',
                              style: AppTypography.h3.copyWith(
                                color: AppColors.secondaryDark,
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 10),
                            _ScheduleHighlightCard(
                              item:
                                  happeningNow ??
                                  const ItineraryItemModel(
                                    id: 'default-now',
                                    category: 'Activity',
                                    placeName: 'Santa Fe, Bantayan',
                                    location: 'Santa Fe, Bantayan',
                                    title: 'Island Hopping',
                                    startTime: '9:00 AM',
                                    endTime: '10:00 AM',
                                  ),
                              icon: Icons.landscape_rounded,
                              onTap: () => _openItinerary(
                                trip,
                                happeningNow?.dayNumber ?? activeDay,
                              ),
                            ),
                            const SizedBox(height: 20),

                            // 5. UP NEXT
                            Text(
                              'Up Next',
                              style: AppTypography.h3.copyWith(
                                color: AppColors.secondaryDark,
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 10),
                            _ScheduleHighlightCard(
                              item:
                                  upNext ??
                                  const ItineraryItemModel(
                                    id: 'default-next',
                                    category: 'Check-in',
                                    placeName: 'Kota Beach Resort',
                                    location: 'Kota Beach Resort',
                                    title: 'Check in at Kota Resort',
                                    startTime: '10:00 AM',
                                    endTime: '12:00 PM',
                                  ),
                              icon: Iconsax.home_25,
                              onTap: () => _openItinerary(
                                trip,
                                upNext?.dayNumber ?? activeDay,
                              ),
                            ),
                          ],
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          bottomNavigationBar: AppBottomNavigation(
            currentIndex: widget.groupId != null ? 3 : 1,
          ),
        );
      },
    );
  }
}

class _HeroTripCard extends StatelessWidget {
  final TripModel trip;
  final VoidCallback? onActionsTap;
  final VoidCallback? onLeaveTap;

  const _HeroTripCard({required this.trip, this.onActionsTap, this.onLeaveTap});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.secondaryDark, width: 2.0),
        boxShadow: const [
          BoxShadow(
            color: AppColors.secondaryDark,
            offset: Offset(0, 5),
            blurRadius: 0,
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
            clipBehavior: Clip.antiAlias,
            child: TripMapBanner(
              status: trip.status,
              height: 78,
              imageAsset: 'assets/cover.png',
            ),
          ),
          Container(
            height: 1.8,
            width: double.infinity,
            color: AppColors.secondaryDark,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Title + Organizer-only 3-dot Trip Actions button
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (trip.groupName.trim().isNotEmpty) ...[
                            TripGroupPill(groupName: trip.groupName),
                            const SizedBox(height: 3),
                          ],
                          Text(
                            trip.name,
                            style: AppTypography.h2.copyWith(
                              color: AppColors.secondaryDark,
                              fontSize: 25,
                              fontWeight: FontWeight.w800,
                              height: 1.15,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (onActionsTap != null)
                      InkResponse(
                        onTap: onActionsTap,
                        radius: 24,
                        containedInkWell: true,
                        customBorder: const CircleBorder(),
                        child: const SizedBox(
                          width: 44,
                          height: 44,
                          child: Center(child: _OutlinedMoreVertIcon()),
                        ),
                      ),
                    if (onLeaveTap != null)
                      Tooltip(
                        message: 'Leave trip',
                        child: InkWell(
                          onTap: onLeaveTap,
                          child: const SizedBox(
                            width: 48,
                            height: 48,
                            child: Align(
                              alignment: Alignment.centerRight,
                              child: Icon(
                                Icons.logout,
                                color: AppColors.secondaryDark,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                // Location + Overlapping Member Avatars
                Row(
                  children: [
                    const Icon(
                      Iconsax.location,
                      size: 16,
                      color: AppColors.primaryOrange,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        trip.destination,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.bodySmall.copyWith(
                          color: AppColors.carla,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    TripMemberAvatars(
                      members: trip.members,
                      maxVisible: 4,
                      size: 24,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                AppDescriptionCard(
                  minHeight: 68,
                  label: 'ABOUT THIS TRIP',
                  description: trip.description.isNotEmpty
                      ? trip.description
                      : 'No trip description added yet.',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Three vertically stacked outlined circles matching Figma 07.02's menu icon.
class _OutlinedMoreVertIcon extends StatelessWidget {
  const _OutlinedMoreVertIcon();

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(3, (index) {
        return Container(
          width: 5,
          height: 5,
          margin: EdgeInsets.only(bottom: index < 2 ? 3 : 0),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: AppColors.secondaryDark, width: 1.4),
          ),
        );
      }),
    );
  }
}

class _QuickFeatureCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color iconBg;
  final Color cardBg;
  final VoidCallback onTap;

  const _QuickFeatureCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.iconBg,
    required this.cardBg,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.fromLTRB(8, 10, 6, 10),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.secondaryDark, width: 2.0),
          boxShadow: const [
            BoxShadow(
              color: AppColors.secondaryDark,
              offset: Offset(0, 4),
              blurRadius: 0,
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: iconBg,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Center(
                child: Icon(icon, color: AppColors.white, size: 20),
              ),
            ),
            const SizedBox(width: 7),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.titleMedium.copyWith(
                      color: AppColors.secondaryDark,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      height: 1.2,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.caption.copyWith(
                      color: AppColors.secondaryDark,
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      height: 1.2,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(
              Icons.chevron_right_rounded,
              color: AppColors.secondaryDark,
              size: 18,
            ),
          ],
        ),
      ),
    );
  }
}

class _UpcomingTripCard extends StatefulWidget {
  final DateTime? startsAt;
  final String fullDateRange;
  final int? totalDays;
  final VoidCallback onReachedStart;
  final DateTime Function() now;

  const _UpcomingTripCard({
    super.key,
    required this.startsAt,
    required this.fullDateRange,
    required this.totalDays,
    required this.onReachedStart,
    required this.now,
  });

  @override
  State<_UpcomingTripCard> createState() => _UpcomingTripCardState();
}

class _UpcomingTripCardState extends State<_UpcomingTripCard> {
  Timer? _timer;
  bool _refreshRequested = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {});
      final start = widget.startsAt;
      if (start != null &&
          !widget.now().isBefore(start) &&
          !_refreshRequested) {
        _refreshRequested = true;
        widget.onReachedStart();
      }
    });
  }

  @override
  void didUpdateWidget(covariant _UpcomingTripCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.startsAt != widget.startsAt) _refreshRequested = false;
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final start = widget.startsAt;
    final remaining = start?.difference(widget.now());
    final seconds = remaining == null || remaining.isNegative
        ? 0
        : remaining.inSeconds;
    final day = seconds ~/ 86400;
    final hour = (seconds ~/ 3600) % 24;
    final minute = (seconds ~/ 60) % 60;
    final starting = remaining != null && remaining.inSeconds <= 0;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      decoration: BoxDecoration(
        color: AppColors.primaryNavy,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.secondaryDark, width: 2),
        boxShadow: const [
          BoxShadow(color: AppColors.secondaryDark, offset: Offset(0, 5)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'TRIP STARTS IN',
                      style: AppTypography.caption.copyWith(
                        color: AppColors.white,
                        letterSpacing: 1,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    if (start == null)
                      Text(
                        'Date unavailable',
                        style: AppTypography.h3.copyWith(
                          color: AppColors.white,
                        ),
                      )
                    else if (starting)
                      Text(
                        'Starting now',
                        style: AppTypography.h2.copyWith(
                          color: AppColors.white,
                          fontWeight: FontWeight.w800,
                        ),
                      )
                    else
                      RichText(
                        text: TextSpan(
                          style: AppTypography.h1.copyWith(
                            color: AppColors.white,
                            fontWeight: FontWeight.w800,
                          ),
                          children: [
                            TextSpan(
                              text: '$day',
                              style: const TextStyle(
                                color: AppColors.semanticYellow,
                              ),
                            ),
                            TextSpan(text: day == 1 ? ' day' : ' days'),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              const _DashedWeatherBadge(),
            ],
          ),
          if (start != null) ...[
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: _CountdownCell(
                    value: day,
                    label: 'DAYS',
                    highlighted: true,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _CountdownCell(value: hour, label: 'HOURS'),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _CountdownCell(value: minute, label: 'MINS'),
                ),
              ],
            ),
          ],
          const SizedBox(height: 16),
          const _DashedDivider(),
          const SizedBox(height: 10),
          Row(
            children: [
              const Icon(
                Iconsax.calendar_1,
                color: AppColors.semanticYellow,
                size: 16,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  widget.fullDateRange,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.bodySmall.copyWith(
                    color: AppColors.white,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (widget.totalDays != null)
                Text(
                  '${widget.totalDays} ${widget.totalDays == 1 ? 'day' : 'days'}',
                  style: AppTypography.bodySmall.copyWith(
                    color: AppColors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CountdownCell extends StatelessWidget {
  final int value;
  final String label;
  final bool highlighted;
  const _CountdownCell({
    required this.value,
    required this.label,
    this.highlighted = false,
  });

  @override
  Widget build(BuildContext context) {
    final color = highlighted ? AppColors.secondaryDark : AppColors.white;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
      decoration: BoxDecoration(
        color: highlighted ? AppColors.semanticYellow : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: highlighted ? AppColors.secondaryDark : AppColors.white,
          width: 2,
        ),
      ),
      child: Column(
        children: [
          Text(
            value.toString().padLeft(2, '0'),
            key: ValueKey('countdown-$label'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.h2.copyWith(
              color: color,
              fontWeight: FontWeight.w800,
              height: 1.1,
            ),
          ),
          Text(
            label,
            style: AppTypography.caption.copyWith(
              color: color,
              fontWeight: FontWeight.w700,
              letterSpacing: 1,
            ),
          ),
        ],
      ),
    );
  }
}

class _DayProgressCard extends StatefulWidget {
  final int currentDay;
  final List<TripDaySchedule> days;
  final String fullDateRange;
  const _DayProgressCard({
    super.key,
    required this.currentDay,
    required this.days,
    required this.fullDateRange,
  });

  @override
  State<_DayProgressCard> createState() => _DayProgressCardState();
}

class _DayProgressCardState extends State<_DayProgressCard> {
  late final PageController _pages = PageController(
    initialPage: (widget.currentDay - 1) ~/ 5,
  );

  @override
  void didUpdateWidget(covariant _DayProgressCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentDay != widget.currentDay ||
        oldWidget.days.length != widget.days.length) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _pages.hasClients) {
          _pages.jumpToPage((widget.currentDay - 1) ~/ 5);
        }
      });
    }
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final days = widget.days;
    final currentDay = widget.currentDay;
    final fullDateRange = widget.fullDateRange;
    final totalDays = days.length;

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      decoration: BoxDecoration(
        color: AppColors.primaryNavy,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.secondaryDark, width: 2.0),
        boxShadow: const [
          BoxShadow(
            color: AppColors.secondaryDark,
            offset: Offset(0, 5),
            blurRadius: 0,
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top row: Day X of Y + Weather dashed circle
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: RichText(
                    text: TextSpan(
                      children: [
                        TextSpan(
                          text: 'Day ',
                          style: AppTypography.h1.copyWith(
                            color: AppColors.white,
                            fontSize: 30,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        TextSpan(
                          text: '$currentDay',
                          style: AppTypography.h1.copyWith(
                            color: AppColors.semanticYellow,
                            fontSize: 32,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        TextSpan(
                          text: ' of $totalDays',
                          style: AppTypography.h3.copyWith(
                            color: AppColors.white.withValues(alpha: 0.85),
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              const _DashedWeatherBadge(),
            ],
          ),
          const SizedBox(height: 12),

          // Keep the progress segments and their days on the same page.
          SizedBox(
            height: 84,
            child: PageView.builder(
              key: const ValueKey('trip-progress-pages'),
              controller: _pages,
              itemCount: (totalDays + 4) ~/ 5,
              itemBuilder: (context, page) {
                final start = page * 5;
                final end = (start + 5).clamp(0, totalDays);
                final pageDays = days.sublist(start, end);
                final slots = totalDays < 5 ? totalDays : 5;
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var i = 0; i < slots; i++)
                      Expanded(
                        child: i >= pageDays.length
                            ? const SizedBox.shrink()
                            : Padding(
                                padding: EdgeInsets.only(
                                  right: i == slots - 1 ? 0 : 8,
                                ),
                                child: _DayProgressIndicator(
                                  day: pageDays[i],
                                  currentDay: currentDay,
                                ),
                              ),
                      ),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: 14),

          // Dashed divider
          const _DashedDivider(),
          const SizedBox(height: 10),

          // Footer date range
          Row(
            children: [
              const Icon(
                Iconsax.calendar_1,
                color: AppColors.semanticYellow,
                size: 16,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  fullDateRange,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.bodySmall.copyWith(
                    color: AppColors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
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

class _DayProgressIndicator extends StatelessWidget {
  final TripDaySchedule day;
  final int currentDay;
  const _DayProgressIndicator({required this.day, required this.currentDay});

  @override
  Widget build(BuildContext context) {
    final isCurrent = day.dayNumber == currentDay;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          key: ValueKey('trip-progress-bar-${day.dayNumber}'),
          height: 9,
          decoration: BoxDecoration(
            color: day.dayNumber <= currentDay
                ? AppColors.semanticYellow
                : AppColors.white.withValues(alpha: 0.25),
            borderRadius: BorderRadius.circular(99),
            border: Border.all(color: AppColors.secondaryDark, width: 1.4),
          ),
        ),
        const SizedBox(height: 12),
        Container(
          key: ValueKey('trip-progress-day-${day.dayNumber}'),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: isCurrent ? AppColors.semanticYellow : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isCurrent
                  ? AppColors.secondaryDark
                  : AppColors.white.withValues(alpha: 0.75),
              width: 1.5,
            ),
          ),
          child: Column(
            children: [
              Text(
                'Day ${day.dayNumber}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.caption.copyWith(
                  color: isCurrent
                      ? AppColors.secondaryDark
                      : AppColors.white.withValues(alpha: 0.85),
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 1),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    day.dateLabel,
                    maxLines: 1,
                    style: AppTypography.titleMedium.copyWith(
                      color: isCurrent
                          ? AppColors.secondaryDark
                          : AppColors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _DashedWeatherBadge extends StatelessWidget {
  const _DashedWeatherBadge();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 46,
      height: 46,
      child: CustomPaint(
        painter: _DashedCirclePainter(color: AppColors.white),
        child: const Center(
          child: Icon(Icons.cloud_rounded, color: AppColors.white, size: 24),
        ),
      ),
    );
  }
}

class _DashedCirclePainter extends CustomPainter {
  final Color color;

  const _DashedCirclePainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color.withValues(alpha: 0.85)
      ..strokeWidth = 1.6
      ..style = PaintingStyle.stroke;

    const dashCount = 16;
    const sweep = (3.14159265 * 2) / dashCount;
    final rect = Rect.fromLTWH(1, 1, size.width - 2, size.height - 2);

    for (int i = 0; i < dashCount; i++) {
      canvas.drawArc(rect, i * sweep, sweep * 0.55, false, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _DashedCirclePainter oldDelegate) =>
      oldDelegate.color != color;
}

class _DashedDivider extends StatelessWidget {
  const _DashedDivider();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const dashWidth = 5.0;
        const dashSpace = 4.0;
        final count = (constraints.maxWidth / (dashWidth + dashSpace)).floor();
        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: List.generate(count, (_) {
            return Container(
              width: dashWidth,
              height: 1.2,
              color: AppColors.white.withValues(alpha: 0.45),
            );
          }),
        );
      },
    );
  }
}

class _ScheduleHighlightCard extends StatelessWidget {
  final ItineraryItemModel item;
  final IconData icon;
  final VoidCallback onTap;

  const _ScheduleHighlightCard({
    required this.item,
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.secondaryDark, width: 2.0),
          boxShadow: const [
            BoxShadow(
              color: AppColors.secondaryDark,
              offset: Offset(0, 4),
              blurRadius: 0,
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              width: 68,
              height: 68,
              decoration: BoxDecoration(
                color: AppColors.primaryNavy,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Center(
                child: Icon(icon, color: AppColors.white, size: 30),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Category pill
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 2.5,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF8DA2BF),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      item.category,
                      style: AppTypography.badge.copyWith(
                        color: AppColors.white,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.titleLarge.copyWith(
                      color: AppColors.secondaryDark,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      const Icon(
                        Iconsax.location5,
                        size: 13,
                        color: AppColors.primaryNavy,
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          item.location,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.caption.copyWith(
                            color: AppColors.secondaryDark,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      const Icon(
                        Iconsax.clock5,
                        size: 13,
                        color: AppColors.primaryNavy,
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          item.timeRange,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.caption.copyWith(
                            color: AppColors.secondaryDark,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            const Icon(
              Icons.chevron_right_rounded,
              color: AppColors.secondaryDark,
              size: 24,
            ),
          ],
        ),
      ),
    );
  }
}

class _RsvpCard extends StatelessWidget {
  final String response;
  final ValueChanged<bool> onSelect;

  const _RsvpCard({required this.response, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    final isGoing = response == 'going';
    final isNotGoing = response == 'not_going';
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.secondaryDark, width: 2),
        boxShadow: const [
          BoxShadow(
            color: AppColors.secondaryDark,
            offset: Offset(0, 4),
            blurRadius: 0,
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Your RSVP',
            style: AppTypography.titleMedium.copyWith(
              color: AppColors.secondaryDark,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: AppButton(
                  text: 'Going',
                  variant: isGoing
                      ? AppButtonVariant.primaryNavy
                      : AppButtonVariant.secondary,
                  size: AppButtonSize.small,
                  customHeight: 40,
                  borderRadius: 12,
                  iconLeading: Icon(
                    Icons.check_circle_outline,
                    size: 18,
                    color: isGoing ? AppColors.white : AppColors.secondaryDark,
                  ),
                  onPressed: () {
                    if (!isGoing) onSelect(true);
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: AppButton(
                  text: 'Not Going',
                  variant: isNotGoing
                      ? AppButtonVariant.primaryOrange
                      : AppButtonVariant.secondary,
                  size: AppButtonSize.small,
                  customHeight: 40,
                  borderRadius: 12,
                  iconLeading: Icon(
                    Icons.highlight_off,
                    size: 18,
                    color: isNotGoing
                        ? AppColors.white
                        : AppColors.secondaryDark,
                  ),
                  onPressed: () {
                    if (!isNotGoing) onSelect(false);
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
