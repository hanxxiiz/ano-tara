import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../components/atoms/app_button.dart';
import '../../../../components/molecules/app_empty_state.dart';
import '../../../../components/organisms/app_top_bar.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_typography.dart';
import '../../../../core/theme/slide_page_route.dart';
import '../../../trips/presentation/screens/trip_overview_screen.dart';
import '../../data/schedule_repository.dart';
import '../../domain/schedule_models.dart';
import '../widgets/schedule_widgets.dart';

enum _InvitesFilter { clashes, fit, all }

/// Full review list of pending trip invitations grouped by conflict status and month.
class TripInvitesScreen extends StatefulWidget {
  const TripInvitesScreen({super.key, this.repository});

  final ScheduleRepository? repository;

  @override
  State<TripInvitesScreen> createState() => _TripInvitesScreenState();
}

class _TripInvitesScreenState extends State<TripInvitesScreen> {
  late final ScheduleRepository _repo =
      widget.repository ?? ScheduleRepository.instance;

  late _InvitesFilter _filter;
  String? _busyTripId;

  @override
  void initState() {
    super.initState();
    final initial = _repo.summaryNotifier.value;
    _filter = initial.clashingInviteCount > 0
        ? _InvitesFilter.clashes
        : _InvitesFilter.all;
    _repo.load();
  }

  Future<void> _respond(ScheduleTrip trip, bool accept) async {
    if (_busyTripId != null) return;
    setState(() => _busyTripId = trip.id);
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
      if (mounted) setState(() => _busyTripId = null);
    }
  }

  void _openDetail(ScheduleTrip trip, ScheduleSummary summary) {
    showScheduleTripDetailSheet(
      context: context,
      trip: trip,
      conflicts: summary.conflictsForPending(trip.id),
      onRespond: (accept) => _respond(trip, accept),
      onOpenTripOverview: () {
        Navigator.of(
          context,
        ).push(SlidePageRoute<void>(page: TripOverviewScreen(tripId: trip.id)));
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.white,
      appBar: const AppTopBar(title: 'Trip Invites'),
      body: ValueListenableBuilder<ScheduleSummary>(
        valueListenable: _repo.summaryNotifier,
        builder: (context, summary, _) {
          final filtered = switch (_filter) {
            _InvitesFilter.clashes => summary.clashingInvites,
            _InvitesFilter.fit => summary.fittingInvites,
            _InvitesFilter.all => summary.pendingInvites,
          };

          final helperText = switch (_filter) {
            _InvitesFilter.clashes =>
              'Answer these first \u2014 they overlap trips you\u2019re going on.',
            _InvitesFilter.fit => 'These dates are free on your schedule.',
            _InvitesFilter.all =>
              'All pending trip invitations waiting for your answer.',
          };

          final grouped = <DateTime, List<ScheduleTrip>>{};
          for (final invite in filtered) {
            final key = DateTime(invite.startsAt.year, invite.startsAt.month);
            grouped.putIfAbsent(key, () => []).add(invite);
          }

          return RefreshIndicator(
            onRefresh: () => _repo.load(force: true),
            color: AppColors.primaryNavy,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 28),
              children: [
                Text(
                  'Waiting on You',
                  style: AppTypography.h4.copyWith(
                    color: AppColors.secondaryDark,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 12),
                _WaitingOnYouBanner(summary: summary),
                const SizedBox(height: 16),
                _InvitesTabs(
                  labels: [
                    'Clashes ${summary.clashingInviteCount}',
                    'Fit ${summary.fittingInviteCount}',
                    'All ${summary.pendingCount}',
                  ],
                  selectedIndex: _filter.index,
                  onChanged: (i) =>
                      setState(() => _filter = _InvitesFilter.values[i]),
                ),
                const SizedBox(height: 10),
                Text(
                  helperText,
                  style: AppTypography.bodySmall.copyWith(
                    color: AppColors.slate,
                    fontSize: 12.5,
                  ),
                ),
                const SizedBox(height: 16),
                if (filtered.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: AppEmptyState(
                      icon: Iconsax.calendar_tick,
                      title: summary.pendingCount == 0
                          ? 'All caught up!'
                          : 'Nothing in this filter',
                      message: summary.pendingCount == 0
                          ? 'You have no pending trip invitations right now.'
                          : 'Try switching tabs to see your other invitations.',
                    ),
                  )
                else
                  for (final entry in grouped.entries) ...[
                    Text(
                      fullMonthYear(entry.key),
                      style: AppTypography.h4.copyWith(
                        color: AppColors.secondaryDark,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 10),
                    _InvitesMonthCard(
                      invites: entry.value,
                      summary: summary,
                      busyTripId: _busyTripId,
                      onTapInvite: (trip) => _openDetail(trip, summary),
                      onRespond: _respond,
                      onSeeOnCalendar: (trip) =>
                          Navigator.of(context).pop<DateTime>(trip.startsAt),
                    ),
                    const SizedBox(height: 18),
                  ],
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Three-segment filter with vertical dividers, as in the design.
class _InvitesTabs extends StatelessWidget {
  const _InvitesTabs({
    required this.labels,
    required this.selectedIndex,
    required this.onChanged,
  });

  final List<String> labels;
  final int selectedIndex;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 46,
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.secondaryDark, width: 2),
        boxShadow: const [
          BoxShadow(
            color: AppColors.secondaryDark,
            offset: Offset(0, 3),
            blurRadius: 0,
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onChanged(i),
                child: Container(
                  decoration: BoxDecoration(
                    color: i == selectedIndex
                        ? AppColors.primaryNavy
                        : AppColors.white,
                    border: i > 0
                        ? const Border(
                            left: BorderSide(
                              color: AppColors.secondaryDark,
                              width: 1.5,
                            ),
                          )
                        : null,
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    labels[i],
                    maxLines: 1,
                    style: AppTypography.titleMedium.copyWith(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: i == selectedIndex
                          ? AppColors.white
                          : AppColors.secondaryDark,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _WaitingOnYouBanner extends StatelessWidget {
  const _WaitingOnYouBanner({required this.summary});

  final ScheduleSummary summary;

  @override
  Widget build(BuildContext context) {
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
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                '${summary.pendingCount}',
                style: AppTypography.h1.copyWith(
                  color: AppColors.white,
                  fontSize: 30,
                  fontWeight: FontWeight.w800,
                  height: 1.0,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                summary.pendingCount == 1
                    ? 'invite to answer'
                    : 'invites to answer',
                style: AppTypography.titleLarge.copyWith(
                  color: AppColors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Divider(
            height: 1,
            thickness: 1,
            color: AppColors.white.withValues(alpha: 0.28),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 14,
            runSpacing: 4,
            children: [
              Text(
                '${summary.clashingInviteCount} clash with your trips',
                style: AppTypography.bodySmall.copyWith(
                  color: AppColors.white.withValues(alpha: 0.95),
                  fontWeight: FontWeight.w600,
                  fontSize: 12.5,
                ),
              ),
              Text(
                '${summary.fittingInviteCount} fit your dates',
                style: AppTypography.bodySmall.copyWith(
                  color: AppColors.white.withValues(alpha: 0.95),
                  fontWeight: FontWeight.w600,
                  fontSize: 12.5,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _InvitesMonthCard extends StatelessWidget {
  const _InvitesMonthCard({
    required this.invites,
    required this.summary,
    required this.busyTripId,
    required this.onTapInvite,
    required this.onRespond,
    required this.onSeeOnCalendar,
  });

  final List<ScheduleTrip> invites;
  final ScheduleSummary summary;
  final String? busyTripId;
  final ValueChanged<ScheduleTrip> onTapInvite;
  final Future<void> Function(ScheduleTrip trip, bool accept) onRespond;
  final ValueChanged<ScheduleTrip> onSeeOnCalendar;

  @override
  Widget build(BuildContext context) {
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
      child: Column(
        children: [
          for (var i = 0; i < invites.length; i++) ...[
            if (i > 0)
              const Divider(
                height: 1,
                thickness: 1,
                color: AppColors.borderLight,
              ),
            _InviteReviewTile(
              invite: invites[i],
              conflicts: summary.conflictsForPending(invites[i].id),
              isBusy: busyTripId == invites[i].id,
              onTap: () => onTapInvite(invites[i]),
              onDecline: () => onRespond(invites[i], false),
              onAccept: () => onRespond(invites[i], true),
              onSeeOnCalendar: () => onSeeOnCalendar(invites[i]),
            ),
          ],
        ],
      ),
    );
  }
}

class _InviteReviewTile extends StatelessWidget {
  const _InviteReviewTile({
    required this.invite,
    required this.conflicts,
    required this.isBusy,
    required this.onTap,
    required this.onDecline,
    required this.onAccept,
    required this.onSeeOnCalendar,
  });

  final ScheduleTrip invite;
  final List<ScheduleConflict> conflicts;
  final bool isBusy;
  final VoidCallback onTap;
  final VoidCallback onDecline;
  final VoidCallback onAccept;
  final VoidCallback onSeeOnCalendar;

  @override
  Widget build(BuildContext context) {
    final firstConflict = conflicts.isEmpty ? null : conflicts.first;
    final fromPart = invite.inviterFirstName.isNotEmpty
        ? ' \u00b7 from ${invite.inviterFirstName}'
        : '';

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onTap: onTap,
            child: ScheduleCalendarBadge(
              date: invite.startsAt,
              headerColor: AppColors.primaryOrange,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                GestureDetector(
                  onTap: onTap,
                  behavior: HitTestBehavior.opaque,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        invite.name,
                        style: AppTypography.titleLarge.copyWith(
                          color: AppColors.secondaryDark,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${invite.groupName} \u00b7 ${invite.dateRangeLabel}$fromPart',
                        style: AppTypography.bodySmall.copyWith(
                          color: AppColors.slate,
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                ),
                if (firstConflict != null) ...[
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFCE3DA),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      'Clashes with ${firstConflict.goingTrip.name}',
                      style: AppTypography.badge.copyWith(
                        color: const Color(0xFFC73D1C),
                        fontSize: 11.5,
                        letterSpacing: 0,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: AppButton(
                        text: 'Decline',
                        variant: AppButtonVariant.secondary,
                        size: AppButtonSize.small,
                        customHeight: 40,
                        borderRadius: 12,
                        isDisabled: isBusy,
                        onPressed: onDecline,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: AppButton(
                        text: 'Accept',
                        variant: AppButtonVariant.primaryOrange,
                        size: AppButtonSize.small,
                        customHeight: 40,
                        borderRadius: 12,
                        isLoading: isBusy,
                        onPressed: onAccept,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                GestureDetector(
                  onTap: onSeeOnCalendar,
                  child: Text(
                    'See on calendar',
                    style: AppTypography.bodySmall.copyWith(
                      color: AppColors.primaryNavy,
                      fontWeight: FontWeight.w700,
                      fontSize: 12.5,
                      decoration: TextDecoration.underline,
                      decorationColor: AppColors.primaryNavy,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
