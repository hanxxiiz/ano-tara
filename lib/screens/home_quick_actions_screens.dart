import 'package:flutter/material.dart';
import '../components/molecules/app_empty_state.dart';
import '../components/atoms/app_filter_button.dart';
import 'package:anotara/components/molecules/app_toast.dart';
import 'package:iconsax/iconsax.dart';

import '../components/atoms/app_button.dart';
import '../components/atoms/app_icon.dart';
import '../components/molecules/app_bottom_sheet.dart';
import '../components/molecules/app_filter_sort_sheet.dart';
import '../components/organisms/nudge_members_sheet.dart';
import '../core/constants/app_colors.dart';
import '../core/constants/app_typography.dart';
import '../features/trips/data/trip_detail_data.dart';
import '../features/trips/data/trip_repository.dart';
import '../features/trips/domain/trip_view_models.dart'
    show TripExpenseItem, TripExpenseSettlement;
import '../features/trips/presentation/screens/trip_expense_settlements_screen.dart';
import '../features/trips/presentation/screens/trip_overview_screen.dart';
import '../features/trips/presentation/widgets/trip_card_widgets.dart';
import '../models/trip_participant.dart';

enum _TripFilter { all, ongoing, upcoming, past }

enum _BalanceSort { highest, lowest, newest, oldest }

enum _ResponseSort { most, least, nearest, farthest }

String _peso(double amount) {
  final digits = amount.toStringAsFixed(2).split('.');
  final whole = digits.first.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => ',',
  );
  return '₱$whole.${digits.last}';
}

class UnsettledExpensesScreen extends StatefulWidget {
  const UnsettledExpensesScreen({super.key});

  @override
  State<UnsettledExpensesScreen> createState() =>
      _UnsettledExpensesScreenState();
}

class _UnsettledExpensesScreenState extends State<UnsettledExpensesScreen> {
  var _filter = _TripFilter.all;
  var _sort = _BalanceSort.highest;
  late final _records = [
    for (final (id, amount, share, title) in [
      ('seed-trip-1', 2100.0, 420.0, 'Seafood dinner'),
      ('seed-trip-2', 1850.0, 370.0, 'Surf lessons'),
      ('seed-trip-4', 2250.0, 450.0, 'Island tour deposit'),
    ])
      if (TripRepository.instance.getTripById(id) case final trip?)
        (
          trip: trip,
          expense: TripExpenseItem(
            id: 'home-preview-$id',
            dayNumber: 1,
            category: 'Trip expense',
            title: title,
            totalAmount: amount,
            paidByName: 'Trip organizer',
            isPaidByYou: false,
            settlements: [
              TripExpenseSettlement(
                id: '$id-payer',
                memberName: 'Trip organizer',
                amount: amount - share,
                isPaidAtPurchase: true,
                isSettled: true,
              ),
              TripExpenseSettlement(
                id: '$id-you',
                memberName: 'You',
                amount: share,
                isCurrentUser: true,
                isSettled: false,
              ),
            ],
          ),
        ),
  ];

  Future<void> _openFilter() async {
    final result = await showAppBottomSheet<(_TripFilter, _BalanceSort)>(
      context,
      isFilter: true,
      builder: (_) => AppFilterSortSheet<_TripFilter, _BalanceSort>(
        title: 'Filter Trips',
        filterTitle: 'Show',
        filterOptions: _TripFilter.values,
        filterLabel: (filter) => switch (filter) {
          _TripFilter.all => 'All Trips',
          _TripFilter.ongoing => 'Ongoing Trips',
          _TripFilter.upcoming => 'Upcoming Trips',
          _TripFilter.past => 'Past Trips',
        },
        initialFilter: _filter,
        defaultFilter: _TripFilter.all,
        sortOptions: _BalanceSort.values,
        sortLabel: (sort) => switch (sort) {
          _BalanceSort.highest => 'Highest Balance First',
          _BalanceSort.lowest => 'Lowest Balance First',
          _BalanceSort.newest => 'Most Recent Trip',
          _BalanceSort.oldest => 'Oldest Trip',
        },
        initialSort: _sort,
        defaultSort: _BalanceSort.highest,
      ),
    );
    if (!mounted || result == null) return;
    setState(() {
      _filter = result.$1;
      _sort = result.$2;
    });
  }

  @override
  Widget build(BuildContext context) {
    final visible =
        _records
            .where(
              (record) => switch (_filter) {
                _TripFilter.all => true,
                _TripFilter.ongoing => record.trip.status == TripStatus.ongoing,
                _TripFilter.upcoming =>
                  record.trip.status == TripStatus.upcoming,
                _TripFilter.past =>
                  record.trip.status == TripStatus.completed ||
                      record.trip.status == TripStatus.cancelled,
              },
            )
            .toList()
          ..sort(
            (a, b) => switch (_sort) {
              _BalanceSort.highest => b.expense.stillToReceiveAmount.compareTo(
                a.expense.stillToReceiveAmount,
              ),
              _BalanceSort.lowest => a.expense.stillToReceiveAmount.compareTo(
                b.expense.stillToReceiveAmount,
              ),
              _BalanceSort.newest => b.trip.sortDate.compareTo(a.trip.sortDate),
              _BalanceSort.oldest => a.trip.sortDate.compareTo(b.trip.sortDate),
            },
          );
    final total = _records.fold<double>(
      0,
      (sum, row) => sum + row.expense.stillToReceiveAmount,
    );
    return _ActionPage(
      title: 'Unsettled Expenses',
      children: [
        _Summary(
          color: AppColors.primaryNavy,
          icon: Iconsax.wallet_25,
          children: [
            const Text('Total Amount Owed'),
            Text(
              _peso(total),
              style: AppTypography.h1.copyWith(
                color: Colors.white,
                fontSize: 36,
              ),
            ),
            Text(
              '${_records.length} unpaid expenses  •  ${_records.length} trips',
            ),
          ],
        ),
        _ListHeading(
          title: 'Outstanding Balances',
          action: 'Filter',
          onTap: _openFilter,
        ),
        if (visible.isEmpty)
          const AppEmptyState(
            icon: Iconsax.wallet_search5,
            title: 'All squared away',
            message: 'No expenses match these filters.',
          ),
        for (final record in visible)
          _TripCard(
            trip: record.trip,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Your balance'),
                        Text(
                          _peso(record.expense.stillToReceiveAmount),
                          style: AppTypography.h2,
                        ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      const Text('Trip total'),
                      Text(
                        _peso(record.expense.totalAmount),
                        style: AppTypography.titleMedium,
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 10),
              AppButton(
                text: 'View Expense Details',
                variant: AppButtonVariant.secondary,
                customHeight: 39,
                borderRadius: 11,
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => TripExpenseSettlementsScreen(
                      expense: record.expense,
                      tripStatus: tripDetailData(record.trip).status,
                      totalDays: record.trip.totalDays,
                    ),
                  ),
                ),
              ),
            ],
          ),
      ],
    );
  }
}

class PendingResponsesScreen extends StatefulWidget {
  const PendingResponsesScreen({super.key});

  @override
  State<PendingResponsesScreen> createState() => _PendingResponsesScreenState();
}

class _PendingResponsesScreenState extends State<PendingResponsesScreen> {
  var _sort = _ResponseSort.most;
  final _nudged = <String>{};
  late final _records = [
    for (final (id, total, names) in [
      (
        'seed-trip-1',
        20,
        [
          'Jessa',
          'Nico',
          'Ana',
          'Mika',
          'Paolo',
          'Ella',
          'John',
          'Bea',
          'Luis',
          'Lara',
        ],
      ),
      ('seed-trip-4', 12, ['Camille', 'Sam', 'Noah', 'Isabel', 'Gab', 'Ria']),
    ])
      if (TripRepository.instance.getTripById(id) case final trip?)
        (
          trip: trip,
          total: total,
          members: [
            for (final (index, name) in names.indexed)
              TripParticipant(
                id: '$id:$index',
                name: name,
                username: name.toLowerCase(),
                status: TripResponseStatus.pending,
              ),
          ],
        ),
  ];

  Future<void> _openSort() async {
    final result = await showAppBottomSheet<(Null, _ResponseSort)>(
      context,
      isFilter: true,
      builder: (_) => AppFilterSortSheet<Null, _ResponseSort>(
        title: 'Sort By',
        filterTitle: null,
        filterOptions: const [],
        filterLabel: (_) => '',
        initialFilter: null,
        defaultFilter: null,
        sortOptions: _ResponseSort.values,
        sortLabel: (sort) => switch (sort) {
          _ResponseSort.most => 'Most Pending First (default)',
          _ResponseSort.least => 'Least Pending First',
          _ResponseSort.nearest => 'Nearest Trip Date First',
          _ResponseSort.farthest => 'Farthest Trip Date First',
        },
        initialSort: _sort,
        defaultSort: _ResponseSort.most,
        applyLabel: 'Apply',
      ),
    );
    if (mounted && result != null) setState(() => _sort = result.$2);
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    int distance(TripModel trip) =>
        trip.sortDate.difference(now).inMinutes.abs();
    final visible = [..._records]
      ..sort(
        (a, b) => switch (_sort) {
          _ResponseSort.most => b.members.length.compareTo(a.members.length),
          _ResponseSort.least => a.members.length.compareTo(b.members.length),
          _ResponseSort.nearest => distance(a.trip).compareTo(distance(b.trip)),
          _ResponseSort.farthest => distance(
            b.trip,
          ).compareTo(distance(a.trip)),
        },
      );
    final total = _records.fold<int>(0, (sum, record) => sum + record.total);
    final pending = _records.fold<int>(
      0,
      (sum, record) => sum + record.members.length,
    );
    return _ActionPage(
      title: 'Pending Responses',
      children: [
        _Summary(
          color: AppColors.primaryOrange,
          icon: Iconsax.sms_star5,
          children: [
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '$pending ',
                    style: AppTypography.h1.copyWith(
                      color: Colors.white,
                      fontSize: 36,
                    ),
                  ),
                  const TextSpan(text: 'yet to reply'),
                ],
              ),
            ),
            Text('Across ${_records.length} trips'),
          ],
          footer: [
            const SizedBox(height: 5),
            _Progress(total == 0 ? 0 : (total - pending) / total),
            Text('${total - pending} of $total replied'),
          ],
        ),
        _ListHeading(
          title: 'Awaiting Replies',
          action: 'Sort',
          onTap: _openSort,
        ),
        if (visible.isEmpty)
          const AppEmptyState(
            icon: Iconsax.tick_circle5,
            title: 'Everyone has answered',
            message: 'No trips are waiting for replies.',
          ),
        for (final row in visible)
          _TripCard(
            trip: row.trip,
            trailing: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => TripOverviewScreen(tripId: row.trip.id),
                ),
              ),
              child: const Text('View trip  →'),
            ),
            children: [
              Text(
                '${row.total - row.members.length} of ${row.total} replied',
                style: AppTypography.titleLarge,
              ),
              const SizedBox(height: 7),
              _Progress((row.total - row.members.length) / row.total),
              const SizedBox(height: 10),
              Row(
                spacing: 10,
                children: [
                  Expanded(
                    child: AppButton(
                      text: 'Nudge All',
                      variant: AppButtonVariant.primaryNavy,
                      customHeight: 39,
                      borderRadius: 11,
                      onPressed:
                          row.members.every(
                            (member) => _nudged.contains(member.id),
                          )
                          ? null
                          : () {
                              setState(
                                () => _nudged.addAll(
                                  row.members.map((member) => member.id),
                                ),
                              );
                              showAppToast(
                                context,
                                'Preview reminders marked as sent',
                              );
                            },
                    ),
                  ),
                  Expanded(
                    child: AppButton(
                      text: 'View Members',
                      variant: AppButtonVariant.secondary,
                      customHeight: 39,
                      borderRadius: 11,
                      onPressed: () => showNudgeMembersSheet(
                        context: context,
                        title: 'Haven’t Replied',
                        showReminderHint: true,
                        pendingParticipants: [
                          for (final member in row.members)
                            member.copyWith(
                              isNudged: _nudged.contains(member.id),
                            ),
                        ],
                        onNudgeParticipant: (id) =>
                            setState(() => _nudged.add(id)),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
      ],
    );
  }
}

class _ActionPage extends StatelessWidget {
  const _ActionPage({required this.title, required this.children});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.white,
    appBar: TripSubTopBar(title: title),
    body: SafeArea(
      top: false,
      child: RefreshIndicator(
        color: AppColors.primaryNavy,
        onRefresh: () async {
          await TripRepository.instance.loadPersistedTrips();
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(17, 24, 17, 28),
          children: children,
        ),
      ),
    ),
  );
}

BoxDecoration _cardDecoration(Color color) => BoxDecoration(
  color: color,
  borderRadius: BorderRadius.circular(13),
  border: Border.all(color: AppColors.secondaryDark, width: 2),
  boxShadow: kTripHardShadow,
);

class _Summary extends StatelessWidget {
  const _Summary({
    required this.color,
    required this.icon,
    required this.children,
    this.footer = const [],
  });
  final Color color;
  final IconData icon;
  final List<Widget> children;
  final List<Widget> footer;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: _cardDecoration(color),
    child: DefaultTextStyle(
      style: AppTypography.bodySmall.copyWith(color: Colors.white),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            spacing: 12,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: children,
                ),
              ),
              DashedCircleIconBadge(
                size: 60,
                child: AppIcon(icon, color: Colors.white, size: 32),
              ),
            ],
          ),
          ...footer,
        ],
      ),
    ),
  );
}

class _ListHeading extends StatelessWidget {
  const _ListHeading({
    required this.title,
    required this.action,
    required this.onTap,
  });
  final String title;
  final String action;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 25, bottom: 17),
    child: Row(
      spacing: 10,
      children: [
        Expanded(child: Text(title, style: AppTypography.titleLarge)),
        OutlinedButton.icon(
          onPressed: onTap,
          style: OutlinedButton.styleFrom(
            foregroundColor: AppColors.secondaryDark,
            backgroundColor: AppColors.secondaryLight,
            side: const BorderSide(color: AppColors.secondaryDark, width: 2),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(11),
            ),
          ),
          icon: const Icon(kFilterIcon, size: 16),
          label: Text(action),
        ),
      ],
    ),
  );
}

class _TripCard extends StatelessWidget {
  const _TripCard({required this.trip, required this.children, this.trailing});
  final TripModel trip;
  final Widget? trailing;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 24),
    decoration: _cardDecoration(AppColors.white),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            spacing: 8,
            children: [
              const DecoratedBox(
                decoration: BoxDecoration(
                  color: AppColors.primaryOrange,
                  borderRadius: BorderRadius.all(Radius.circular(7)),
                ),
                child: Padding(
                  padding: EdgeInsets.all(7),
                  child: Icon(
                    Icons.route_outlined,
                    color: Colors.white,
                    size: 20,
                  ),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(trip.name, style: AppTypography.titleLarge),
                    Text(trip.dateRangeLabel, style: AppTypography.caption),
                  ],
                ),
              ),
              if (trailing != null) trailing!,
            ],
          ),
        ),
        const Divider(height: 2, thickness: 2, color: AppColors.secondaryDark),
        Padding(
          padding: const EdgeInsets.all(11),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ],
    ),
  );
}

class _Progress extends StatelessWidget {
  const _Progress(this.value);
  final double value;
  @override
  Widget build(BuildContext context) => LinearProgressIndicator(
    value: value,
    minHeight: 16,
    borderRadius: BorderRadius.circular(12),
    backgroundColor: AppColors.secondaryLight,
    color: AppColors.secondaryDark,
  );
}
