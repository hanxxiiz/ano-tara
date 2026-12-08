import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../components/atoms/app_button.dart';
import '../../../../components/molecules/app_toast.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_typography.dart';
import '../../../trips/data/trip_repository.dart';
import '../../data/schedule_repository.dart';
import '../../domain/schedule_models.dart';

const Color _ink = AppColors.secondaryDark;
const Color _clashFill = Color(0xFFFCE3DA);
const Color _clashText = Color(0xFFC73D1C);
const Color _goingPillBg = Color(0xFFDCE7F5);
const Color _pendingPillBg = Color(0xFFFFEE9F);
const Color _pendingPillText = Color(0xFF7A5900);

const List<BoxShadow> _hardShadow = [
  BoxShadow(color: _ink, offset: Offset(0, 4), blurRadius: 0),
];

enum ScheduleBadgeKind { going, clash, pending }

class ScheduleLoadFeedback extends StatelessWidget {
  const ScheduleLoadFeedback({
    super.key,
    required this.repository,
    required this.retryLabel,
  });

  final ScheduleRepository repository;
  final String retryLabel;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ScheduleLoadState>(
      valueListenable: repository.loadState,
      builder: (context, state, _) => switch (state) {
        ScheduleLoadState.loading => const LinearProgressIndicator(
          color: AppColors.primaryNavy,
          semanticsLabel: 'Loading schedule',
        ),
        ScheduleLoadState.failed => Center(
          child: TextButton(
            onPressed: () => repository.load(force: true),
            child: Text(retryLabel),
          ),
        ),
        ScheduleLoadState.ready => const SizedBox.shrink(),
      },
    );
  }
}

/// Compact status pill (`Going`, `Clash`, `Pending`).
class ScheduleStatusPill extends StatelessWidget {
  const ScheduleStatusPill({super.key, required this.kind});

  final ScheduleBadgeKind kind;

  @override
  Widget build(BuildContext context) {
    final (bg, fg, label) = switch (kind) {
      ScheduleBadgeKind.going => (_goingPillBg, AppColors.primaryNavy, 'Going'),
      ScheduleBadgeKind.clash => (_clashFill, _clashText, 'Clash'),
      ScheduleBadgeKind.pending => (
        _pendingPillBg,
        _pendingPillText,
        'Pending',
      ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        label,
        style: AppTypography.badge.copyWith(
          color: fg,
          fontSize: 11.5,
          letterSpacing: 0,
        ),
      ),
    );
  }
}

/// Tear-off calendar badge with two binder rings, colored month header, and day number.
class ScheduleCalendarBadge extends StatelessWidget {
  const ScheduleCalendarBadge({
    super.key,
    required this.date,
    required this.headerColor,
    this.showYear = false,
    this.width = 46,
    this.height = 50,
  });

  final DateTime date;
  final Color headerColor;
  final bool showYear;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final ringWidth = showYear ? 5.0 : 3.5;
    final ringHeight = showYear ? 10.0 : 7.0;
    final ringTopOffset = showYear ? 5.0 : 3.5;
    final radius = showYear ? 14.0 : 10.0;

    return SizedBox(
      width: width,
      height: height + ringTopOffset,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            top: ringTopOffset,
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              decoration: BoxDecoration(
                color: AppColors.white,
                borderRadius: BorderRadius.circular(radius),
                border: Border.all(color: _ink, width: 2),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: EdgeInsets.symmetric(vertical: showYear ? 3 : 2),
                    decoration: BoxDecoration(
                      color: headerColor,
                      border: const Border(
                        bottom: BorderSide(color: _ink, width: 1.5),
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      shortMonthUpper(date.month),
                      style: AppTypography.badge.copyWith(
                        color: AppColors.white,
                        fontSize: showYear ? 11.5 : 9.5,
                        height: 1.1,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          '${date.day}',
                          style: AppTypography.titleLarge.copyWith(
                            color: _ink,
                            fontSize: showYear ? 24 : 17,
                            fontWeight: FontWeight.w800,
                            height: 1.0,
                          ),
                        ),
                        if (showYear) ...[
                          const SizedBox(height: 2),
                          Text(
                            '${date.year}',
                            style: AppTypography.caption.copyWith(
                              color: AppColors.carla,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              height: 1.0,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            top: 0,
            left: width * 0.24,
            child: Container(
              width: ringWidth,
              height: ringHeight,
              decoration: BoxDecoration(
                color: _ink,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          Positioned(
            top: 0,
            right: width * 0.24,
            child: Container(
              width: ringWidth,
              height: ringHeight,
              decoration: BoxDecoration(
                color: _ink,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Interactive month calendar showing accepted Going bars (navy), Pending invite
/// bars (orange), day-overlap clash highlights, and multi-pending count badges.
class ScheduleCalendarCard extends StatelessWidget {
  const ScheduleCalendarCard({
    super.key,
    required this.visibleMonth,
    required this.today,
    required this.selectedDay,
    required this.summary,
    this.availableDays = const {},
    required this.showGoing,
    required this.showPending,
    required this.onToggleGoing,
    required this.onTogglePending,
    required this.onPreviousMonth,
    required this.onNextMonth,
    required this.onTodayPressed,
    required this.onDayTapped,
  });

  final DateTime visibleMonth;
  final DateTime today;
  final DateTime? selectedDay;
  final ScheduleSummary summary;
  final Set<DateTime> availableDays;
  final bool showGoing;
  final bool showPending;
  final VoidCallback onToggleGoing;
  final VoidCallback onTogglePending;
  final VoidCallback onPreviousMonth;
  final VoidCallback onNextMonth;
  final VoidCallback onTodayPressed;
  final ValueChanged<DateTime> onDayTapped;

  static const List<String> _weekdayHeaders = [
    'S',
    'M',
    'T',
    'W',
    'T',
    'F',
    'S',
  ];

  @override
  Widget build(BuildContext context) {
    final firstOfMonth = DateTime(visibleMonth.year, visibleMonth.month, 1);
    final lastOfMonth = DateTime(visibleMonth.year, visibleMonth.month + 1, 0);
    // Sunday-first offset: Sun (7) -> 0, Mon (1) -> 1, ..., Sat (6) -> 6.
    final leadingDays = firstOfMonth.weekday % 7;
    final gridStart = firstOfMonth.subtract(Duration(days: leadingDays));
    final totalCells = leadingDays + lastOfMonth.day;
    final rowCount = (totalCells / 7).ceil();

    final todayOnly = scheduleDateOnly(today);
    final selectedOnly = selectedDay == null
        ? null
        : scheduleDateOnly(selectedDay!);

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _ink, width: 2),
        boxShadow: _hardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Month title + Today / < / > controls
          Row(
            children: [
              Expanded(
                child: Text(
                  fullMonthYear(firstOfMonth),
                  style: AppTypography.h4.copyWith(
                    fontWeight: FontWeight.w800,
                    color: _ink,
                  ),
                ),
              ),
              _CalendarHeaderPill(label: 'Today', onTap: onTodayPressed),
              const SizedBox(width: 6),
              _CalendarNavCircle(
                key: const ValueKey('schedule-cal-prev'),
                icon: Icons.chevron_left_rounded,
                tooltip: 'Previous month',
                onTap: onPreviousMonth,
              ),
              const SizedBox(width: 6),
              _CalendarNavCircle(
                key: const ValueKey('schedule-cal-next'),
                icon: Icons.chevron_right_rounded,
                tooltip: 'Next month',
                onTap: onNextMonth,
              ),
            ],
          ),
          const SizedBox(height: 12),
          // Filter toggles & Clash legend
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _CalendarFilterPill(
                key: const ValueKey('calendar-filter-going'),
                color: AppColors.primaryNavy,
                label: 'Going \u00b7 ${summary.goingCount}',
                active: showGoing,
                onTap: onToggleGoing,
              ),
              _CalendarFilterPill(
                key: const ValueKey('calendar-filter-pending'),
                color: AppColors.primaryOrange,
                label: 'Pending \u00b7 ${summary.pendingCount}',
                active: showPending,
                onTap: onTogglePending,
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 14,
                    height: 14,
                    decoration: BoxDecoration(
                      color: _clashFill,
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(
                        color: AppColors.primaryOrange,
                        width: 1.4,
                      ),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    'Clash',
                    style: AppTypography.bodySmall.copyWith(
                      color: AppColors.carla,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              if (availableDays.isNotEmpty)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.check_circle,
                      color: AppColors.semanticGreen,
                      size: 14,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      'Available',
                      style: AppTypography.bodySmall.copyWith(
                        color: AppColors.carla,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 14),
          // Weekday header row
          Row(
            children: [
              for (final dayLabel in _weekdayHeaders)
                Expanded(
                  child: Center(
                    child: Text(
                      dayLabel,
                      style: AppTypography.caption.copyWith(
                        color: AppColors.shayne,
                        fontWeight: FontWeight.w700,
                        fontSize: 11.5,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          // Month grid
          for (var week = 0; week < rowCount; week++)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                children: [
                  for (var col = 0; col < 7; col++)
                    Expanded(
                      child: Builder(
                        builder: (context) {
                          final cellDate = DateTime(
                            gridStart.year,
                            gridStart.month,
                            gridStart.day + (week * 7 + col),
                          );
                          final prevDate = DateTime(
                            cellDate.year,
                            cellDate.month,
                            cellDate.day - 1,
                          );
                          final nextDate = DateTime(
                            cellDate.year,
                            cellDate.month,
                            cellDate.day + 1,
                          );
                          final inCurrentMonth =
                              cellDate.month == firstOfMonth.month &&
                              cellDate.year == firstOfMonth.year;
                          final isToday = cellDate == todayOnly;
                          final isSelected =
                              selectedOnly != null && cellDate == selectedOnly;

                          final hasGoing =
                              showGoing && summary.hasGoingOnDay(cellDate);
                          final hasPending =
                              showPending && summary.hasPendingOnDay(cellDate);
                          final isClash =
                              showGoing &&
                              showPending &&
                              summary.hasClashOnDay(cellDate);
                          final pendingBadgeCount = showPending
                              ? summary.pendingCountOnDay(cellDate)
                              : 0;

                          final connectGoingLeft =
                              col > 0 &&
                              showGoing &&
                              summary.hasGoingOnDay(prevDate);
                          final connectGoingRight =
                              col < 6 &&
                              showGoing &&
                              summary.hasGoingOnDay(nextDate);

                          final connectPendingLeft =
                              col > 0 &&
                              showPending &&
                              summary.hasPendingOnDay(prevDate);
                          final connectPendingRight =
                              col < 6 &&
                              showPending &&
                              summary.hasPendingOnDay(nextDate);

                          return _CalendarDayCell(
                            date: cellDate,
                            inCurrentMonth: inCurrentMonth,
                            isToday: isToday,
                            isSelected: isSelected,
                            isClash: isClash,
                            isAvailable: availableDays.contains(cellDate),
                            hasGoing: hasGoing,
                            hasPending: hasPending,
                            connectGoingLeft: connectGoingLeft,
                            connectGoingRight: connectGoingRight,
                            connectPendingLeft: connectPendingLeft,
                            connectPendingRight: connectPendingRight,
                            pendingBadgeCount: pendingBadgeCount,
                            onTap: () => onDayTapped(cellDate),
                          );
                        },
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

class _CalendarHeaderPill extends StatelessWidget {
  const _CalendarHeaderPill({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 30,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: AppColors.white,
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: _ink, width: 1.5),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: AppTypography.caption.copyWith(
            color: _ink,
            fontWeight: FontWeight.w700,
            fontSize: 12,
          ),
        ),
      ),
    );
  }
}

class _CalendarNavCircle extends StatelessWidget {
  const _CalendarNavCircle({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            color: AppColors.surfaceMuted,
            shape: BoxShape.circle,
            border: Border.all(color: _ink, width: 1.5),
          ),
          alignment: Alignment.center,
          child: Icon(icon, size: 19, color: _ink),
        ),
      ),
    );
  }
}

class _CalendarFilterPill extends StatelessWidget {
  const _CalendarFilterPill({
    super.key,
    required this.color,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final Color color;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 160),
        opacity: active ? 1.0 : 0.45,
        child: Container(
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: AppColors.white,
            borderRadius: BorderRadius.circular(15),
            border: Border.all(
              color: active ? _ink : AppColors.ann,
              width: 1.5,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 14,
                height: 6,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: AppTypography.caption.copyWith(
                  color: _ink,
                  fontWeight: FontWeight.w700,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CalendarDayCell extends StatelessWidget {
  const _CalendarDayCell({
    required this.date,
    required this.inCurrentMonth,
    required this.isToday,
    required this.isSelected,
    required this.isClash,
    required this.isAvailable,
    required this.hasGoing,
    required this.hasPending,
    required this.connectGoingLeft,
    required this.connectGoingRight,
    required this.connectPendingLeft,
    required this.connectPendingRight,
    required this.pendingBadgeCount,
    required this.onTap,
  });

  final DateTime date;
  final bool inCurrentMonth;
  final bool isToday;
  final bool isSelected;
  final bool isClash;
  final bool isAvailable;
  final bool hasGoing;
  final bool hasPending;
  final bool connectGoingLeft;
  final bool connectGoingRight;
  final bool connectPendingLeft;
  final bool connectPendingRight;
  final int pendingBadgeCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textColor = !inCurrentMonth
        ? AppColors.shayne
        : (isClash ? _clashText : _ink);

    return Semantics(
      button: true,
      label:
          '${shortMonthUpper(date.month)} ${date.day}'
          '${isAvailable ? ', marked available' : ''}',
      child: GestureDetector(
        key: ValueKey(
          'schedule-day-${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}',
        ),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          height: 50,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              // Peach clash highlight or selected cell frame
              Positioned.fill(
                left: 2,
                right: 2,
                top: 2,
                bottom: 2,
                child: Container(
                  decoration: BoxDecoration(
                    color: isClash ? _clashFill : Colors.transparent,
                    borderRadius: BorderRadius.circular(9),
                    border: isSelected
                        ? Border.all(color: _ink, width: 1.6)
                        : null,
                  ),
                ),
              ),
              // Day number + dual bar lanes
              Column(
                children: [
                  const SizedBox(height: 4),
                  Expanded(
                    child: Center(
                      child: Container(
                        width: 26,
                        height: 26,
                        decoration: isToday
                            ? BoxDecoration(
                                color: AppColors.semanticYellow,
                                shape: BoxShape.circle,
                                border: Border.all(color: _ink, width: 1.8),
                              )
                            : null,
                        alignment: Alignment.center,
                        child: Text(
                          '${date.day}',
                          style: AppTypography.titleMedium.copyWith(
                            color: textColor,
                            fontSize: 13.5,
                            fontWeight: (isToday || isSelected || isClash)
                                ? FontWeight.w800
                                : FontWeight.w700,
                            height: 1.0,
                          ),
                        ),
                      ),
                    ),
                  ),
                  // Lane 1: Going bar
                  _BarLane(
                    visible: hasGoing,
                    color: AppColors.primaryNavy,
                    connectLeft: connectGoingLeft,
                    connectRight: connectGoingRight,
                  ),
                  const SizedBox(height: 2),
                  // Lane 2: Pending bar
                  _BarLane(
                    visible: hasPending,
                    color: AppColors.primaryOrange,
                    connectLeft: connectPendingLeft,
                    connectRight: connectPendingRight,
                  ),
                  const SizedBox(height: 4),
                ],
              ),
              if (isAvailable)
                const Positioned(
                  top: 2,
                  left: 2,
                  child: Icon(
                    Icons.check_circle,
                    color: AppColors.semanticGreen,
                    size: 12,
                  ),
                ),
              // Multi-pending invite count badge (e.g. "2")
              if (pendingBadgeCount >= 2)
                Positioned(
                  top: 0,
                  right: 2,
                  child: Container(
                    width: 16,
                    height: 16,
                    decoration: BoxDecoration(
                      color: AppColors.primaryOrange,
                      shape: BoxShape.circle,
                      border: Border.all(color: AppColors.white, width: 1.2),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      '$pendingBadgeCount',
                      style: AppTypography.badge.copyWith(
                        color: AppColors.white,
                        fontSize: 9.5,
                        height: 1.0,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BarLane extends StatelessWidget {
  const _BarLane({
    required this.visible,
    required this.color,
    required this.connectLeft,
    required this.connectRight,
  });

  final bool visible;
  final Color color;
  final bool connectLeft;
  final bool connectRight;

  @override
  Widget build(BuildContext context) {
    if (!visible) return const SizedBox(height: 5.5);

    return Container(
      height: 5.5,
      margin: EdgeInsets.only(
        left: connectLeft ? 0 : 5,
        right: connectRight ? 0 : 5,
      ),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.horizontal(
          left: connectLeft ? Radius.zero : const Radius.circular(3),
          right: connectRight ? Radius.zero : const Radius.circular(3),
        ),
      ),
    );
  }
}

/// Shows the bottom sheet for a tapped calendar date (`Sun, Dec 13`).
Future<void> showScheduleDaySheet({
  required BuildContext context,
  required DateTime day,
  required ScheduleSummary summary,
  bool isAvailable = false,
  required Future<void> Function(ScheduleTrip trip, bool accept) onRespond,
  required ValueChanged<ScheduleTrip> onOpenGoingTrip,
  required ValueChanged<ScheduleTrip> onOpenPendingTrip,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) {
      return _ScheduleDaySheetContent(
        day: scheduleDateOnly(day),
        summary: summary,
        isAvailable: isAvailable,
        onRespond: (trip, accept) async {
          Navigator.of(sheetContext).pop();
          await onRespond(trip, accept);
        },
        onOpenGoingTrip: (trip) {
          Navigator.of(sheetContext).pop();
          onOpenGoingTrip(trip);
        },
        onOpenPendingTrip: (trip) {
          Navigator.of(sheetContext).pop();
          onOpenPendingTrip(trip);
        },
      );
    },
  );
}

class _ScheduleDaySheetContent extends StatelessWidget {
  const _ScheduleDaySheetContent({
    required this.day,
    required this.summary,
    required this.isAvailable,
    required this.onRespond,
    required this.onOpenGoingTrip,
    required this.onOpenPendingTrip,
  });

  final DateTime day;
  final ScheduleSummary summary;
  final bool isAvailable;
  final Future<void> Function(ScheduleTrip trip, bool accept) onRespond;
  final ValueChanged<ScheduleTrip> onOpenGoingTrip;
  final ValueChanged<ScheduleTrip> onOpenPendingTrip;

  @override
  Widget build(BuildContext context) {
    final trips = summary.tripsOnDay(day);
    final goingOnDay = trips.where((t) => t.isGoing).toList(growable: false);
    final pendingOnDay = trips
        .where((t) => t.isPending)
        .toList(growable: false);
    final clashingPending = pendingOnDay
        .where((t) => summary.isClashing(t.id))
        .toList(growable: false);

    final goingNameSummary = goingOnDay.map((t) => t.name).join(', ');
    final badgeHeaderColor = pendingOnDay.isNotEmpty
        ? AppColors.primaryOrange
        : AppColors.primaryNavy;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.86,
      ),
      decoration: const BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Sheet header
              Row(
                children: [
                  Expanded(
                    child: Text(
                      shortWeekdayDate(day),
                      style: AppTypography.h3.copyWith(
                        color: _ink,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  GestureDetector(
                    onTap: () => Navigator.of(context).pop(),
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: AppColors.white,
                        shape: BoxShape.circle,
                        border: Border.all(color: _ink, width: 1.8),
                      ),
                      alignment: Alignment.center,
                      child: const Icon(
                        Icons.close_rounded,
                        size: 18,
                        color: _ink,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              // Summary card with big calendar badge + ratio bar
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.white,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: _ink, width: 2),
                  boxShadow: _hardShadow,
                ),
                child: Row(
                  children: [
                    ScheduleCalendarBadge(
                      date: day,
                      headerColor: badgeHeaderColor,
                      showYear: true,
                      width: 72,
                      height: 76,
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            fullWeekdayUpper(day),
                            style: AppTypography.badge.copyWith(
                              color: AppColors.carla,
                              fontSize: 11,
                              letterSpacing: 0.9,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              Text(
                                '${trips.length}',
                                style: AppTypography.h1.copyWith(
                                  fontSize: 32,
                                  fontWeight: FontWeight.w800,
                                  color: _ink,
                                  height: 1.0,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                trips.length == 1 ? 'trip' : 'trips',
                                style: AppTypography.titleLarge.copyWith(
                                  color: _ink,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                          if (trips.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Container(
                              height: 12,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: _ink, width: 1.5),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: Row(
                                children: [
                                  if (goingOnDay.isNotEmpty)
                                    Expanded(
                                      flex: goingOnDay.length,
                                      child: Container(
                                        color: AppColors.primaryNavy,
                                      ),
                                    ),
                                  if (pendingOnDay.isNotEmpty)
                                    Expanded(
                                      flex: pendingOnDay.length,
                                      child: Container(
                                        color: AppColors.primaryOrange,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                          const SizedBox(height: 8),
                          Text(
                            '${goingOnDay.length} going \u00b7 ${pendingOnDay.length} pending',
                            style: AppTypography.bodySmall.copyWith(
                              color: AppColors.slate,
                              fontSize: 12.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (clashingPending.isNotEmpty && goingOnDay.isNotEmpty) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.primaryOrangeLight,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: AppColors.primaryOrange,
                      width: 1.2,
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.warning_amber_rounded,
                        size: 20,
                        color: _clashText,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text.rich(
                          TextSpan(
                            style: AppTypography.bodySmall.copyWith(
                              color: _clashText,
                              fontSize: 12.5,
                              height: 1.35,
                            ),
                            children: [
                              const TextSpan(
                                text: 'Clash. ',
                                style: TextStyle(fontWeight: FontWeight.w800),
                              ),
                              TextSpan(
                                text:
                                    '${clashingPending.length} ${clashingPending.length == 1 ? 'invite overlaps' : 'invites overlap'} $goingNameSummary, which you\u2019re already going on.',
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 14),
              if (isAvailable)
                const ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    Icons.check_circle,
                    color: AppColors.semanticGreen,
                  ),
                  title: Text(
                    'You marked this date available in a group calendar.',
                  ),
                ),
              if (trips.isEmpty)
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceLight,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: _ink, width: 2),
                  ),
                  child: Text(
                    'No trips or pending invites on this day.',
                    textAlign: TextAlign.center,
                    style: AppTypography.bodyMedium.copyWith(
                      color: AppColors.slate,
                    ),
                  ),
                )
              else
                Container(
                  decoration: BoxDecoration(
                    color: AppColors.white,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: _ink, width: 2),
                    boxShadow: _hardShadow,
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      for (var i = 0; i < trips.length; i++) ...[
                        if (i > 0)
                          const Divider(
                            height: 1,
                            thickness: 1,
                            color: AppColors.borderLight,
                          ),
                        _DaySheetTripRow(
                          trip: trips[i],
                          conflicts: trips[i].isPending
                              ? summary.conflictsForPending(trips[i].id)
                              : const [],
                          onTap: () => trips[i].isGoing
                              ? onOpenGoingTrip(trips[i])
                              : onOpenPendingTrip(trips[i]),
                          onRespond: (accept) => onRespond(trips[i], accept),
                        ),
                      ],
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DaySheetTripRow extends StatelessWidget {
  const _DaySheetTripRow({
    required this.trip,
    required this.conflicts,
    required this.onTap,
    required this.onRespond,
  });

  final ScheduleTrip trip;
  final List<ScheduleConflict> conflicts;
  final VoidCallback onTap;
  final ValueChanged<bool> onRespond;

  @override
  Widget build(BuildContext context) {
    final firstConflict = conflicts.isEmpty ? null : conflicts.first;
    final iconBg = trip.isGoing
        ? AppColors.primaryNavy
        : AppColors.semanticYellow;
    final iconColor = trip.isGoing ? AppColors.white : _ink;
    final iconData = trip.isGoing ? Icons.near_me_rounded : Iconsax.sms;

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: iconBg,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  alignment: Alignment.center,
                  child: Icon(iconData, color: iconColor, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        trip.name,
                        style: AppTypography.titleLarge.copyWith(
                          color: _ink,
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
                      if (firstConflict != null) ...[
                        const SizedBox(height: 3),
                        Text(
                          'Overlaps ${firstConflict.goingTrip.name} \u00b7 ${firstConflict.overlap.formatted}',
                          style: AppTypography.bodySmall.copyWith(
                            color: _clashText,
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                const Icon(Icons.chevron_right_rounded, size: 20, color: _ink),
              ],
            ),
          ),
          if (trip.isPending) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                const SizedBox(width: 56),
                Expanded(
                  child: AppButton(
                    text: 'Decline',
                    variant: AppButtonVariant.secondary,
                    size: AppButtonSize.small,
                    customHeight: 40,
                    borderRadius: 12,
                    onPressed: () => onRespond(false),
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
                    onPressed: () => onRespond(true),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Shows the trip/invite detail bottom sheet matching `Tap a trip — detail sheet.png`.
Future<void> showScheduleTripDetailSheet({
  required BuildContext context,
  required ScheduleTrip trip,
  required List<ScheduleConflict> conflicts,
  required Future<void> Function(bool accept) onRespond,
  required VoidCallback onOpenTripOverview,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) {
      return _ScheduleTripDetailSheetContent(
        trip: trip,
        conflicts: conflicts,
        onRespond: (accept) async {
          Navigator.of(sheetContext).pop();
          await onRespond(accept);
        },
        onOpenTripOverview: () {
          Navigator.of(sheetContext).pop();
          onOpenTripOverview();
        },
      );
    },
  );
}

class _ScheduleTripDetailSheetContent extends StatelessWidget {
  const _ScheduleTripDetailSheetContent({
    required this.trip,
    required this.conflicts,
    required this.onRespond,
    required this.onOpenTripOverview,
  });

  final ScheduleTrip trip;
  final List<ScheduleConflict> conflicts;
  final Future<void> Function(bool accept) onRespond;
  final VoidCallback onOpenTripOverview;

  @override
  Widget build(BuildContext context) {
    final isPending = trip.isPending;
    final heroColor = isPending
        ? AppColors.primaryOrange
        : AppColors.primaryNavy;
    final firstConflict = conflicts.isEmpty ? null : conflicts.first;
    final organizerSubtitle =
        trip.organizerName != null && trip.organizerName!.isNotEmpty
        ? '${trip.groupName} \u00b7 organized by ${trip.organizerName}'
        : trip.groupName;

    final memberCount = trip.participantCount > 0
        ? trip.participantCount
        : trip.goingCount;
    final memberLabel = isPending
        ? '$memberCount ${memberCount == 1 ? 'member' : 'members'} invited'
        : '${trip.goingCount} ${trip.goingCount == 1 ? 'member' : 'members'} going';

    return Container(
      decoration: const BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 42,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.ann,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              // Hero Header Card
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: heroColor,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: _ink, width: 2),
                  boxShadow: _hardShadow,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        ScheduleCalendarBadge(
                          date: trip.startsAt,
                          headerColor: _ink,
                          width: 48,
                          height: 50,
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Text(
                            trip.name,
                            style: AppTypography.h3.copyWith(
                              color: AppColors.white,
                              fontWeight: FontWeight.w800,
                              height: 1.2,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.white.withValues(alpha: 0.24),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Text(
                            isPending ? 'PENDING' : 'GOING',
                            style: AppTypography.badge.copyWith(
                              color: AppColors.white,
                              fontSize: 11,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      organizerSubtitle,
                      style: AppTypography.bodyMedium.copyWith(
                        color: AppColors.white.withValues(alpha: 0.94),
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              // Details Card
              Container(
                decoration: BoxDecoration(
                  color: AppColors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: _ink, width: 1.8),
                ),
                child: Column(
                  children: [
                    _DetailInfoRow(
                      icon: Iconsax.location,
                      iconColor: AppColors.primaryOrange,
                      text: trip.destination.isEmpty
                          ? 'Destination TBD'
                          : trip.destination,
                    ),
                    const Divider(
                      height: 1,
                      thickness: 1,
                      color: AppColors.borderLight,
                    ),
                    _DetailInfoRow(
                      icon: Iconsax.calendar_1,
                      iconColor: AppColors.primaryNavy,
                      text:
                          '${trip.dateRangeLabel} \u00b7 ${trip.durationDays} ${trip.durationDays == 1 ? 'day' : 'days'}',
                    ),
                    const Divider(
                      height: 1,
                      thickness: 1,
                      color: AppColors.borderLight,
                    ),
                    _DetailInfoRow(
                      icon: Iconsax.people,
                      iconColor: _ink,
                      text: memberLabel,
                    ),
                  ],
                ),
              ),
              if (isPending && firstConflict != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 11,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.primaryOrangeLight,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: AppColors.primaryOrange,
                      width: 1.2,
                    ),
                  ),
                  child: Text(
                    'Overlaps ${firstConflict.goingTrip.name} on ${firstConflict.overlap.formatted}.',
                    style: AppTypography.bodyMedium.copyWith(
                      color: _clashText,
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              if (isPending)
                Row(
                  children: [
                    Expanded(
                      child: AppButton(
                        text: 'Decline',
                        variant: AppButtonVariant.secondary,
                        borderRadius: 14,
                        customHeight: 46,
                        onPressed: () => onRespond(false),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: AppButton(
                        text: 'Accept',
                        variant: AppButtonVariant.primaryOrange,
                        borderRadius: 14,
                        customHeight: 46,
                        onPressed: () => onRespond(true),
                      ),
                    ),
                  ],
                )
              else
                AppButton(
                  text: 'View Trip Overview',
                  variant: AppButtonVariant.primaryNavy,
                  borderRadius: 14,
                  customHeight: 46,
                  onPressed: onOpenTripOverview,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DetailInfoRow extends StatelessWidget {
  const _DetailInfoRow({
    required this.icon,
    required this.iconColor,
    required this.text,
  });

  final IconData icon;
  final Color iconColor;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Icon(icon, size: 19, color: iconColor),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              style: AppTypography.bodyMedium.copyWith(
                color: _ink,
                fontWeight: FontWeight.w500,
                fontSize: 13.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Shows the `Accept anyway?` overlap confirmation modal with a visual timeline
/// comparing the already-accepted trip against the pending invite.
Future<bool> showClashingInviteConfirmDialog({
  required BuildContext context,
  required ScheduleTrip pendingTrip,
  required ScheduleConflict primaryConflict,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    barrierDismissible: true,
    builder: (dialogContext) {
      return Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        child: Container(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
          decoration: BoxDecoration(
            color: AppColors.white,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: _ink, width: 2),
            boxShadow: _hardShadow,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: AppColors.primaryOrangeLight,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: AppColors.primaryOrange,
                        width: 1.5,
                      ),
                    ),
                    alignment: Alignment.center,
                    child: const Icon(
                      Icons.warning_amber_rounded,
                      size: 26,
                      color: _clashText,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Accept anyway?',
                  style: AppTypography.h2.copyWith(
                    color: _ink,
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'You\u2019re already going on ${primaryConflict.goingTrip.name}. Accepting ${pendingTrip.name} books you on both trips from ${primaryConflict.overlap.formatted}.',
                  style: AppTypography.bodyMedium.copyWith(
                    color: AppColors.carla,
                    fontSize: 13.5,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 14),
                _OverlapTimelineCard(
                  goingTrip: primaryConflict.goingTrip,
                  pendingTrip: pendingTrip,
                  overlap: primaryConflict.overlap,
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: AppButton(
                        text: 'Cancel',
                        variant: AppButtonVariant.secondary,
                        borderRadius: 14,
                        customHeight: 46,
                        onPressed: () => Navigator.of(dialogContext).pop(false),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: AppButton(
                        text: 'Accept anyway',
                        variant: AppButtonVariant.primaryOrange,
                        borderRadius: 14,
                        customHeight: 46,
                        onPressed: () => Navigator.of(dialogContext).pop(true),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
  return confirmed ?? false;
}

class _OverlapTimelineCard extends StatelessWidget {
  const _OverlapTimelineCard({
    required this.goingTrip,
    required this.pendingTrip,
    required this.overlap,
  });

  final ScheduleTrip goingTrip;
  final ScheduleTrip pendingTrip;
  final ScheduleDateRange overlap;

  List<DateTime> _buildWindowDays() {
    final earliest = goingTrip.startsAt.isBefore(pendingTrip.startsAt)
        ? goingTrip.startsAt
        : pendingTrip.startsAt;
    final latest = goingTrip.endsAt.isAfter(pendingTrip.endsAt)
        ? goingTrip.endsAt
        : pendingTrip.endsAt;

    var start = earliest.subtract(const Duration(days: 1));
    var end = latest.add(const Duration(days: 1));
    var span = end.difference(start).inDays + 1;

    if (span < 7) {
      final pad = (7 - span) ~/ 2;
      start = start.subtract(Duration(days: pad));
      end = start.add(const Duration(days: 6));
      span = 7;
    } else if (span > 9) {
      // Keep the mini timeline focused on 9 days centered around the overlap.
      start = overlap.start.subtract(const Duration(days: 3));
      end = start.add(const Duration(days: 8));
      span = 9;
    }

    return [
      for (var i = 0; i < span; i++)
        DateTime(start.year, start.month, start.day + i),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final days = _buildWindowDays();

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      decoration: BoxDecoration(
        color: AppColors.surfaceLight,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.borderLight, width: 1.5),
      ),
      child: Column(
        children: [
          // Day numbers row
          Row(
            children: [
              for (final d in days)
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    decoration: BoxDecoration(
                      color:
                          (!d.isBefore(overlap.start) &&
                              !d.isAfter(overlap.end))
                          ? _clashFill
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      '${d.day}',
                      style: AppTypography.caption.copyWith(
                        color:
                            (!d.isBefore(overlap.start) &&
                                !d.isAfter(overlap.end))
                            ? _clashText
                            : _ink,
                        fontWeight: FontWeight.w800,
                        fontSize: 11.5,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          // Going trip bar
          _MiniTimelineRow(
            days: days,
            trip: goingTrip,
            color: AppColors.primaryNavy,
          ),
          const SizedBox(height: 4),
          // Pending trip bar
          _MiniTimelineRow(
            days: days,
            trip: pendingTrip,
            color: AppColors.primaryOrange,
          ),
          const SizedBox(height: 10),
          // Legend
          Row(
            children: [
              Expanded(
                child: _TimelineLegendItem(
                  color: AppColors.primaryNavy,
                  label: goingTrip.name,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _TimelineLegendItem(
                  color: AppColors.primaryOrange,
                  label: pendingTrip.name,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MiniTimelineRow extends StatelessWidget {
  const _MiniTimelineRow({
    required this.days,
    required this.trip,
    required this.color,
  });

  final List<DateTime> days;
  final ScheduleTrip trip;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var i = 0; i < days.length; i++)
          Expanded(
            child: Builder(
              builder: (context) {
                final covered = trip.coversDay(days[i]);
                if (!covered) return const SizedBox(height: 7);
                final prevCovered = i > 0 && trip.coversDay(days[i - 1]);
                final nextCovered =
                    i + 1 < days.length && trip.coversDay(days[i + 1]);
                return Container(
                  height: 7,
                  margin: EdgeInsets.only(
                    left: prevCovered ? 0 : 3,
                    right: nextCovered ? 0 : 3,
                  ),
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.horizontal(
                      left: prevCovered
                          ? Radius.zero
                          : const Radius.circular(4),
                      right: nextCovered
                          ? Radius.zero
                          : const Radius.circular(4),
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}

class _TimelineLegendItem extends StatelessWidget {
  const _TimelineLegendItem({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 12,
          height: 5,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.caption.copyWith(
              color: AppColors.carla,
              fontSize: 11,
              fontWeight: FontWeight.w600,
              height: 1.2,
            ),
          ),
        ),
      ],
    );
  }
}

/// Handles accepting or declining a pending invite with clash confirmation and toast feedback.
Future<void> executeScheduleInviteResponse({
  required BuildContext context,
  required ScheduleTrip trip,
  required ScheduleSummary summary,
  required bool accept,
  required Future<String> Function(String tripId, {required bool accept})
  respond,
}) async {
  if (accept) {
    final conflicts = summary.conflictsForPending(trip.id);
    if (conflicts.isNotEmpty) {
      final confirmed = await showClashingInviteConfirmDialog(
        context: context,
        pendingTrip: trip,
        primaryConflict: conflicts.first,
      );
      if (!confirmed || !context.mounted) return;
    }
  }

  try {
    final result = await respond(trip.id, accept: accept);
    if (!context.mounted) return;
    switch (result) {
      case 'accepted':
        showAppToast(
          context,
          'Joined ${trip.name}!',
          type: AppToastType.success,
        );
      case 'declined':
        showAppToast(
          context,
          'Declined ${trip.name}.',
          type: AppToastType.success,
        );
      case 'expired':
        showAppToast(
          context,
          'This trip has already ended.',
          type: AppToastType.info,
        );
      case 'cancelled':
        showAppToast(
          context,
          'This trip was cancelled.',
          type: AppToastType.info,
        );
      default:
        showAppToast(
          context,
          accept ? 'Accepted ${trip.name}.' : 'Declined ${trip.name}.',
          type: AppToastType.success,
        );
    }
  } on TripException catch (e) {
    if (context.mounted) {
      showAppToast(context, e.message, type: AppToastType.error);
    }
  } catch (e) {
    if (context.mounted) {
      showAppToast(
        context,
        'Could not update your response: $e',
        type: AppToastType.error,
      );
    }
  }
}
