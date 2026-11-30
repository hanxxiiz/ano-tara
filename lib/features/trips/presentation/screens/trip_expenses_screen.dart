import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';
import '../../../../components/atoms/app_button.dart';
import '../../../../components/atoms/app_icon.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_typography.dart';
import '../../domain/trip_view_models.dart';
import '../widgets/trip_card_widgets.dart';
import 'trip_expense_settlements_screen.dart';
import 'trip_edit_expense_screen.dart';

/// Day-by-day expense list for active and historical trips.
class TripExpensesScreen extends StatefulWidget {
  final TripDetailData trip;
  final int initialDay;
  final List<TripExpenseItem>? expenses;
  final ValueChanged<List<TripExpenseItem>>? onExpensesChanged;

  const TripExpensesScreen({
    super.key,
    required this.trip,
    this.initialDay = 1,
    this.expenses,
    this.onExpensesChanged,
  });

  @override
  State<TripExpensesScreen> createState() => _TripExpensesScreenState();
}

class _TripExpensesScreenState extends State<TripExpensesScreen> {
  late int _selectedDay;
  late List<TripExpenseItem> _expenses;

  @override
  void initState() {
    super.initState();
    _selectedDay = widget.initialDay.clamp(1, widget.trip.totalDays);
    _expenses = List<TripExpenseItem>.from(
      widget.expenses ?? widget.trip.expenses,
    );
  }

  void _updateExpense(TripExpenseItem updated) {
    setState(() {
      final idx = _expenses.indexWhere((e) => e.id == updated.id);
      if (idx != -1) {
        _expenses[idx] = updated;
      }
    });
    widget.onExpensesChanged?.call(List<TripExpenseItem>.from(_expenses));
  }

  void _deleteExpense(String expenseId) {
    setState(() {
      _expenses.removeWhere((e) => e.id == expenseId);
    });
    widget.onExpensesChanged?.call(List<TripExpenseItem>.from(_expenses));
  }

  Future<void> _addExpense() async {
    final names = widget.trip.memberResponses.map((member) => member.fullName);
    final members = [
      for (final (index, name) in (names.isEmpty ? ['You'] : names).indexed)
        TripExpenseSettlement(
          id: '${widget.trip.id}:$index',
          memberName: name,
          isCurrentUser: index == 0,
          amount: 0,
          isSettled: false,
        ),
    ];
    final draft = TripExpenseItem(
      id: '${widget.trip.id}:expense:${DateTime.now().microsecondsSinceEpoch}',
      dayNumber: _selectedDay,
      category: 'Other',
      title: '',
      totalAmount: 0,
      paidByName: members.first.memberName,
      isPaidByYou: true,
      settlements: members,
    );
    final result = await Navigator.of(context).push<TripEditExpenseResult>(
      MaterialPageRoute(
        builder: (_) => TripEditExpenseScreen(
          expense: draft,
          totalDays: widget.trip.totalDays,
          availableTripMembers: members,
          isNew: true,
        ),
      ),
    );
    final expense = result?.updatedExpense;
    if (!mounted || expense == null) return;
    setState(() => _expenses.add(expense));
    widget.onExpensesChanged?.call(List.of(_expenses));
  }

  Widget _addButton() => AppButton(
    text: 'Add Expense',
    variant: AppButtonVariant.secondary,
    size: AppButtonSize.small,
    borderRadius: 15,
    iconLeading: const Icon(Icons.add, size: 20),
    onPressed: _addExpense,
  );

  @override
  Widget build(BuildContext context) {
    final daySubtitle = (_selectedDay - 1) < widget.trip.fullDayDates.length
        ? widget.trip.fullDayDates[_selectedDay - 1]
        : 'Day $_selectedDay';

    final dayExpenses = _expenses
        .where((e) => e.dayNumber == _selectedDay)
        .toList();

    return Scaffold(
      backgroundColor: AppColors.white,
      appBar: const TripSubTopBar(title: 'View Expenses'),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 28),
          children: [
            TripDayStepperHeader(
              currentDay: _selectedDay,
              totalDays: widget.trip.totalDays,
              dateSubtitle: daySubtitle,
              onDayChanged: (day) => setState(() => _selectedDay = day),
            ),
            const SizedBox(height: 24),
            if (dayExpenses.isEmpty) ...[
              const SizedBox(height: 60),
              const Center(
                child: CircleAvatar(
                  radius: 83,
                  backgroundColor: AppColors.primaryOrange,
                  child: AppIcon(
                    Iconsax.wallet_25,
                    size: 84,
                    color: AppColors.white,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'No expenses yet',
                textAlign: TextAlign.center,
                style: AppTypography.titleMedium.copyWith(
                  color: AppColors.black,
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: Text(
                  widget.trip.isReadOnly
                      ? 'No expenses were recorded for this day.'
                      : 'Keep track of your trip spending by adding your first expense.',
                  textAlign: TextAlign.center,
                  style: AppTypography.bodyMedium.copyWith(
                    color: AppColors.black,
                    fontSize: 14,
                  ),
                ),
              ),
              const SizedBox(height: 24),
            ] else
              ...dayExpenses.map(
                (expense) => Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: _ExpenseListCard(
                    expense: expense,
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => TripExpenseSettlementsScreen(
                            expense: expense,
                            tripStatus: widget.trip.status,
                            totalDays: widget.trip.totalDays,
                            onExpenseUpdated: _updateExpense,
                            onExpenseDeleted: () => _deleteExpense(expense.id),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            if (!widget.trip.isReadOnly)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: _addButton(),
              ),
          ],
        ),
      ),
    );
  }
}

class _ExpenseListCard extends StatelessWidget {
  final TripExpenseItem expense;
  final VoidCallback onTap;

  const _ExpenseListCard({required this.expense, required this.onTap});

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
          boxShadow: kTripHardShadow,
        ),
        child: Row(
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: AppColors.primaryOrange,
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Center(
                child: Icon(
                  Icons.lunch_dining_rounded,
                  color: AppColors.white,
                  size: 32,
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 22,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEB9C88),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      expense.category,
                      style: AppTypography.caption.copyWith(
                        color: AppColors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 11,
                      ),
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    expense.title,
                    style: AppTypography.titleMedium.copyWith(
                      color: AppColors.secondaryDark,
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      const AppIcon(
                        Iconsax.wallet_25,
                        color: AppColors.primaryOrange,
                        size: 13,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        '₱${expense.totalAmount.toStringAsFixed(2)}',
                        style: AppTypography.bodySmall.copyWith(
                          color: AppColors.carla,
                          fontWeight: FontWeight.w600,
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      const AppIcon(
                        Iconsax.user5,
                        color: AppColors.primaryOrange,
                        size: 13,
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          'Paid by: ${expense.paidByName}',
                          style: AppTypography.bodySmall.copyWith(
                            color: AppColors.carla,
                            fontSize: 12.5,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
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
