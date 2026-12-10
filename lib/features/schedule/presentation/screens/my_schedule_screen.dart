import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../components/organisms/app_top_bar.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_typography.dart';
import '../../../../core/theme/slide_page_route.dart';
import '../../../../screens/groups/availability_repository.dart';
import '../../../trips/data/trip_mappers.dart';
import '../../../trips/presentation/screens/trip_overview_screen.dart';
import '../../data/schedule_repository.dart';
import '../../domain/schedule_models.dart';
import '../widgets/schedule_widgets.dart';
import 'trip_invites_screen.dart';

/// Personal trip calendar showing Going trips, Pending invites, and overlaps.
class MyScheduleScreen extends StatefulWidget {
  const MyScheduleScreen({
    super.key,
    this.repository,
    this.loadAvailableDates,
    this.initialMonth,
    this.todayOverride,
  });

  final ScheduleRepository? repository;
  final Future<Set<DateTime>> Function(DateTime start, DateTime end)?
  loadAvailableDates;
  final DateTime? initialMonth;
  final DateTime? todayOverride;

  @override
  State<MyScheduleScreen> createState() => _MyScheduleScreenState();
}

class _MyScheduleScreenState extends State<MyScheduleScreen> {
  late final ScheduleRepository _repo =
      widget.repository ?? ScheduleRepository.instance;

  late DateTime _visibleMonth;
  late Future<Set<DateTime>> _availability;
  DateTime? _selectedDay;
  bool _showGoing = true;
  bool _showPending = true;
  bool _busy = false;
  late final VoidCallback _stopWatching;

  DateTime get _today => widget.todayOverride == null
      ? tripDay(DateTime.now().toUtc().toIso8601String())!
      : scheduleDateOnly(widget.todayOverride!);

  @override
  void initState() {
    super.initState();
    final base = widget.initialMonth ?? _today;
    _visibleMonth = DateTime(base.year, base.month, 1);
    _stopWatching = _repo.watch();
    _availability = _loadAvailability();
  }

  @override
  void dispose() {
    _stopWatching();
    super.dispose();
  }

  Future<Set<DateTime>> _loadAvailability() async {
    final month = _visibleMonth;
    final start = DateTime(month.year, month.month, 1 - month.weekday % 7);
    final end = DateTime(month.year, month.month + 1, 1);
    final load =
        widget.loadAvailableDates ??
        AvailabilityRepository().loadMyAvailableDates;
    return load(start, end);
  }

  void _showMonth(DateTime date) {
    final month = DateTime(date.year, date.month, 1);
    if (month == _visibleMonth) return;
    _visibleMonth = month;
    _availability = _loadAvailability();
  }

  Future<void> _refresh() async {
    setState(() => _availability = _loadAvailability());
    await Future.wait<void>([
      _repo.load(force: true),
      _availability.then<void>((_) {}, onError: (Object _) {}),
    ]);
  }

  void _shiftMonth(int delta) {
    setState(() {
      _showMonth(DateTime(_visibleMonth.year, _visibleMonth.month + delta, 1));
    });
  }

  void _jumpToToday() {
    final today = _today;
    setState(() {
      _showMonth(today);
      _selectedDay = today;
    });
  }

  Future<void> _openReviewInvites() async {
    final focusDate = await Navigator.of(context).push<DateTime>(
      SlidePageRoute<DateTime>(page: TripInvitesScreen(repository: _repo)),
    );
    if (!mounted || focusDate == null) return;
    setState(() {
      _showMonth(focusDate);
      _selectedDay = scheduleDateOnly(focusDate);
    });
  }

  Future<void> _respond(ScheduleTrip trip, bool accept) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await executeScheduleInviteResponse(
        context: context,
        trip: trip,
        summary: _repo.summaryNotifier.value,
        accept: accept,
        respond: (tripId, {required accept}) =>
            _repo.respondToInvite(tripId, accept: accept),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _openGoingTrip(ScheduleTrip trip) {
    Navigator.of(
      context,
    ).push(SlidePageRoute<void>(page: TripOverviewScreen(tripId: trip.id)));
  }

  void _openTripDetail(ScheduleTrip trip, ScheduleSummary summary) {
    showScheduleTripDetailSheet(
      context: context,
      trip: trip,
      conflicts: trip.isPending
          ? summary.conflictsForPending(trip.id)
          : const [],
      onRespond: (accept) => _respond(trip, accept),
      onOpenTripOverview: () => _openGoingTrip(trip),
    );
  }

  void _onDayTapped(DateTime day, ScheduleSummary summary, bool isAvailable) {
    final dateOnly = scheduleDateOnly(day);
    setState(() {
      _selectedDay = dateOnly;
      _showMonth(dateOnly);
    });

    showScheduleDaySheet(
      context: context,
      day: dateOnly,
      summary: summary,
      isAvailable: isAvailable,
      onRespond: _respond,
      onOpenGoingTrip: _openGoingTrip,
      onOpenPendingTrip: (trip) => _openTripDetail(trip, summary),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.white,
      appBar: AppTopBar(
        title: 'My Schedule',
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Iconsax.lock, size: 14, color: AppColors.slate),
                const SizedBox(width: 4),
                Text(
                  'Only you',
                  style: AppTypography.bodySmall.copyWith(
                    color: AppColors.slate,
                    fontWeight: FontWeight.w600,
                    fontSize: 12.5,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      body: FutureBuilder<Set<DateTime>>(
        future: _availability,
        builder: _buildCalendar,
      ),
    );
  }

  Widget _buildCalendar(
    BuildContext context,
    AsyncSnapshot<Set<DateTime>> availability,
  ) {
    final loading = availability.connectionState != ConnectionState.done;
    final availableDays = loading
        ? const <DateTime>{}
        : availability.data ?? const <DateTime>{};
    return ValueListenableBuilder<ScheduleSummary>(
      valueListenable: _repo.summaryNotifier,
      builder: (context, summary, _) {
        // Design shows only the next 5 entries.
        final comingUp = summary.comingUpTrips(_today).take(5).toList();

        return RefreshIndicator(
          onRefresh: _refresh,
          color: AppColors.primaryNavy,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 32),
            children: [
              ScheduleLoadFeedback(
                repository: _repo,
                retryLabel: "Couldn't load your trips or invitations. Retry",
              ),
              if (summary.pendingCount > 0) ...[
                GestureDetector(
                  key: const ValueKey('schedule-review-invites'),
                  behavior: HitTestBehavior.opaque,
                  onTap: _openReviewInvites,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Needs Your Reply',
                        style: AppTypography.h4.copyWith(
                          color: AppColors.secondaryDark,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 12),
                      _NeedsReplyCard(summary: summary),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
              ],
              Text(
                'Calendar',
                style: AppTypography.h4.copyWith(
                  color: AppColors.secondaryDark,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 12),
              ScheduleCalendarCard(
                visibleMonth: _visibleMonth,
                today: _today,
                selectedDay: _selectedDay,
                summary: summary,
                availableDays: availableDays,
                showGoing: _showGoing,
                showPending: _showPending,
                onToggleGoing: () => setState(() => _showGoing = !_showGoing),
                onTogglePending: () =>
                    setState(() => _showPending = !_showPending),
                onPreviousMonth: () => _shiftMonth(-1),
                onNextMonth: () => _shiftMonth(1),
                onTodayPressed: _jumpToToday,
                onDayTapped: (day) =>
                    _onDayTapped(day, summary, availableDays.contains(day)),
              ),
              const SizedBox(height: 10),
              if (loading)
                const LinearProgressIndicator(color: AppColors.primaryNavy)
              else if (availability.hasError)
                Center(
                  child: TextButton(
                    onPressed: () => setState(() {
                      _availability = _loadAvailability();
                    }),
                    child: const Text("Couldn't load availability. Retry"),
                  ),
                )
              else
                Center(
                  child: Text(
                    'Tap any date to see its trips and availability.',
                    style: AppTypography.bodySmall.copyWith(
                      color: AppColors.slate,
                      fontSize: 12.5,
                    ),
                  ),
                ),
              const SizedBox(height: 22),
              Text(
                'Coming Up',
                style: AppTypography.h4.copyWith(
                  color: AppColors.secondaryDark,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 12),
              ValueListenableBuilder<ScheduleLoadState>(
                valueListenable: _repo.loadState,
                builder: (context, state, _) =>
                    state == ScheduleLoadState.ready || comingUp.isNotEmpty
                    ? _ComingUpCard(
                        trips: comingUp,
                        summary: summary,
                        onTapTrip: (trip) => _openTripDetail(trip, summary),
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _NeedsReplyCard extends StatelessWidget {
  const _NeedsReplyCard({required this.summary});

  final ScheduleSummary summary;

  @override
  Widget build(BuildContext context) {
    final inviteLabel = summary.pendingCount == 1 ? 'invite' : 'invites';

    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: BoxDecoration(
        color: AppColors.primaryOrange,
        borderRadius: BorderRadius.circular(18),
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
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${summary.pendingCount} $inviteLabel',
                      style: AppTypography.h1.copyWith(
                        color: AppColors.white,
                        fontSize: 27,
                        fontWeight: FontWeight.w800,
                        height: 1.05,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'waiting for your answer',
                      style: AppTypography.titleMedium.copyWith(
                        color: AppColors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: AppColors.white.withValues(alpha: 0.24),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Text(
                  'REVIEW \u203a',
                  style: AppTypography.badge.copyWith(
                    color: AppColors.white,
                    fontSize: 12,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Divider(
            height: 1,
            thickness: 1,
            color: AppColors.white.withValues(alpha: 0.28),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 16,
            runSpacing: 6,
            children: [
              _BannerCountBadge(
                icon: Icons.priority_high_rounded,
                text: '${summary.clashingInviteCount} clash with trips',
              ),
              _BannerCountBadge(
                icon: Icons.check_rounded,
                text: '${summary.fittingInviteCount} fit your dates',
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _BannerCountBadge extends StatelessWidget {
  const _BannerCountBadge({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 20,
          height: 20,
          decoration: BoxDecoration(
            color: AppColors.white.withValues(alpha: 0.28),
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          child: Icon(icon, size: 13, color: AppColors.white),
        ),
        const SizedBox(width: 7),
        Text(
          text,
          style: AppTypography.bodySmall.copyWith(
            color: AppColors.white.withValues(alpha: 0.96),
            fontWeight: FontWeight.w600,
            fontSize: 12.5,
          ),
        ),
      ],
    );
  }
}

class _ComingUpCard extends StatelessWidget {
  const _ComingUpCard({
    required this.trips,
    required this.summary,
    required this.onTapTrip,
  });

  final List<ScheduleTrip> trips;
  final ScheduleSummary summary;
  final ValueChanged<ScheduleTrip> onTapTrip;

  @override
  Widget build(BuildContext context) {
    if (trips.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: AppColors.white,
          borderRadius: BorderRadius.circular(18),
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
          'No upcoming trips or pending invites yet.',
          textAlign: TextAlign.center,
          style: AppTypography.bodyMedium.copyWith(color: AppColors.slate),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.secondaryDark, width: 2),
        boxShadow: const [
          BoxShadow(
            color: AppColors.secondaryDark,
            offset: Offset(0, 4),
            blurRadius: 0,
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: Column(
          children: [
            for (var i = 0; i < trips.length; i++) ...[
              if (i > 0)
                const Divider(
                  height: 1,
                  thickness: 1,
                  color: AppColors.borderLight,
                ),
              _ComingUpRow(
                trip: trips[i],
                badgeKind: trips[i].isGoing
                    ? ScheduleBadgeKind.going
                    : (summary.isClashing(trips[i].id)
                          ? ScheduleBadgeKind.clash
                          : ScheduleBadgeKind.pending),
                onTap: () => onTapTrip(trips[i]),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ComingUpRow extends StatelessWidget {
  const _ComingUpRow({
    required this.trip,
    required this.badgeKind,
    required this.onTap,
  });

  final ScheduleTrip trip;
  final ScheduleBadgeKind badgeKind;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final badgeHeaderColor = trip.isGoing
        ? AppColors.primaryNavy
        : AppColors.primaryOrange;

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
        child: Row(
          children: [
            ScheduleCalendarBadge(
              date: trip.startsAt,
              headerColor: badgeHeaderColor,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    trip.name,
                    style: AppTypography.titleLarge.copyWith(
                      color: AppColors.secondaryDark,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${trip.groupName} \u00b7 ${trip.dateRangeLabel}',
                    style: AppTypography.bodySmall.copyWith(
                      color: AppColors.slate,
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            ScheduleStatusPill(kind: badgeKind),
          ],
        ),
      ),
    );
  }
}
