import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';
import 'package:uuid/uuid.dart';
import '../../../../components/atoms/app_button.dart';
import '../../../../components/atoms/app_icon.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_typography.dart';
import '../../../../widgets/expense_widgets.dart';
import '../../../../models/expense_models.dart';
import '../../../../screens/expenses/add_expense_category_screen.dart';
import '../../../../screens/expenses/expense_added_success_screen.dart';
import '../../data/trip_expense_repository.dart';
import '../../domain/trip_view_models.dart';
import '../widgets/trip_card_widgets.dart';
import 'trip_expense_settlements_screen.dart';
import 'trip_edit_expense_screen.dart';

class TripExpensesScreen extends StatefulWidget {
  final TripDetailData trip;
  final int initialDay;
  final TripExpenseRepository? repository;

  const TripExpensesScreen({
    super.key,
    required this.trip,
    this.initialDay = 1,
    this.repository,
  });

  @override
  State<TripExpensesScreen> createState() => _TripExpensesScreenState();
}

class _TripExpensesScreenState extends State<TripExpensesScreen> {
  late final _repository = widget.repository ?? TripExpenseRepository();
  late int _selectedDay = widget.initialDay.clamp(1, widget.trip.totalDays);
  TripExpenseData? _data;
  String? _loadError;
  bool _loading = false;
  bool _showUnassigned = false;
  String? _categoryFilter;
  bool _selecting = false;
  bool _deleting = false;
  final _selectedIds = <String>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  bool _isUnassigned(TripExpenseItem expense) =>
      expense.dayNumber == 0 || expense.dayNumber > widget.trip.totalDays;

  Future<void> _load() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final data = await _repository.load(widget.trip.id);
      if (mounted) {
        setState(() {
          _data = data;
          if (!data.expenses.any(_isUnassigned)) _showUnassigned = false;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _loadError = tripExpenseError(
            error,
            'Could not load expenses. Please try again.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _addExpense() async {
    var addMore = true;
    while (addMore) {
      if (!mounted) return;
      final category = await Navigator.of(context).push<ExpenseCategory>(
        MaterialPageRoute(
          builder: (_) => const AddExpenseCategoryScreen.forTrip(),
        ),
      );
      if (!mounted || category == null) return;
      final result = await _openNewExpenseForm(category);
      final expense = result?.updatedExpense;
      if (!mounted || expense == null) return;
      setState(() {
        _showUnassigned = expense.dayNumber == 0;
        if (!_showUnassigned) _selectedDay = expense.dayNumber;
        _categoryFilter = null;
      });
      addMore =
          await Navigator.of(context).push<bool>(
            MaterialPageRoute(
              builder: (_) => ExpenseAddedSuccessScreen.forTrip(
                expenseTitle: expense.title,
              ),
            ),
          ) ==
          true;
      if (!mounted) return;
      await _load();
      if (_loadError != null ||
          !_data!.eligibleMembers.any((member) => member.isCurrentUser)) {
        return;
      }
    }
  }

  Future<TripEditExpenseResult?> _openNewExpenseForm(ExpenseCategory category) {
    final members = _data!.eligibleMembers;
    final payer = members.firstWhere((member) => member.isCurrentUser);
    final draft = TripExpenseItem(
      id: const Uuid().v4(),
      dayNumber: _showUnassigned ? 0 : _selectedDay,
      category: category.label,
      title: '',
      totalAmount: 0,
      paidById: payer.id,
      paidByName: payer.memberName,
      isPaidByYou: true,
      settlements: members.length > 100 ? [payer] : members,
    );
    return Navigator.of(context).push<TripEditExpenseResult>(
      MaterialPageRoute(
        builder: (_) => TripEditExpenseScreen(
          expense: draft,
          totalDays: widget.trip.totalDays,
          availableTripMembers: members,
          isNew: true,
          onSave: (expense) =>
              _repository.save(widget.trip.id, expense, isNew: true),
        ),
      ),
    );
  }

  void _closeSelection() {
    if (_deleting) return;
    setState(() {
      _selecting = false;
      _selectedIds.clear();
    });
  }

  void _toggleSelection(String id) {
    setState(() {
      if (!_selectedIds.add(id)) _selectedIds.remove(id);
    });
  }

  Future<void> _deleteSelected(List<TripExpenseItem> expenses) async {
    final selected = expenses
        .where((e) => _selectedIds.contains(e.id) && e.canEdit)
        .toList();
    if (_deleting || selected.isEmpty) return;
    final confirmed = await showDeleteExpenseSheet(
      context,
      count: selected.length,
      singleExpenseName: selected.length == 1 ? selected.single.title : null,
    );
    if (!mounted || !confirmed || _deleting) return;

    setState(() => _deleting = true);
    var deleted = 0;
    String? errorMessage;
    for (final expense in selected) {
      try {
        await _repository.delete(expense.id);
        deleted++;
      } catch (error) {
        errorMessage ??= tripExpenseError(
          error,
          'Could not delete an expense. Please try again.',
        );
      }
    }
    if (!mounted) return;
    setState(() {
      _deleting = false;
      _selecting = false;
      _selectedIds.clear();
    });
    if (errorMessage != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            deleted == 0 ? errorMessage : '$deleted deleted. $errorMessage',
          ),
        ),
      );
    }
    await _load();
  }

  Future<void> _openExpense(TripExpenseItem expense) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => TripExpenseSettlementsScreen(
          expense: expense,
          tripStatus: widget.trip.status,
          totalDays: widget.trip.totalDays,
          tripId: widget.trip.id,
          repository: _repository,
          availableTripMembers: _data!.eligibleMembers,
        ),
      ),
    );
    if (mounted) await _load();
  }

  Widget _expenseToolbar(List<String> categories, bool canSelect) {
    return Row(
      children: [
        Expanded(child: Text('Expenses', style: AppTypography.titleLarge)),
        PopupMenuButton<String>(
          tooltip: 'Filter expenses',
          enabled: !_selecting,
          initialValue: _categoryFilter ?? '',
          onSelected: (category) => setState(() {
            _categoryFilter = category.isEmpty ? null : category;
          }),
          itemBuilder: (_) => [
            const PopupMenuItem(value: '', child: Text('All categories')),
            for (final category in categories)
              PopupMenuItem(value: category, child: Text(category)),
          ],
          child: ExpenseToolbarChip(
            icon: Iconsax.setting_4,
            label: 'Filter',
            highlighted: _categoryFilter != null,
          ),
        ),
        if (!widget.trip.isReadOnly) ...[
          const SizedBox(width: 4),
          ExpenseToolbarChip(
            icon: Iconsax.tick_square,
            label: 'Select',
            muted: !canSelect || _selecting,
            onTap: () => setState(() => _selecting = true),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final daySubtitle = (_selectedDay - 1) < widget.trip.fullDayDates.length
        ? widget.trip.fullDayDates[_selectedDay - 1]
        : 'Day $_selectedDay';
    final expenses = _data?.expenses ?? const <TripExpenseItem>[];
    final hasUnassigned = expenses.any(_isUnassigned);
    final dayExpenses = expenses
        .where(
          (expense) => _showUnassigned && hasUnassigned
              ? _isUnassigned(expense)
              : expense.dayNumber == _selectedDay,
        )
        .toList();
    final visible = dayExpenses
        .where(
          (expense) =>
              _categoryFilter == null || expense.category == _categoryFilter,
        )
        .toList();
    final categories =
        dayExpenses.map((expense) => expense.category).toSet().toList()..sort();
    final selectable = visible
        .where((expense) => expense.canEdit)
        .map((expense) => expense.id);
    final canSelect = !widget.trip.isReadOnly && selectable.isNotEmpty;
    final allSelected =
        selectable.isNotEmpty && selectable.every(_selectedIds.contains);
    final requiresMigration = _data?.requiresMigration ?? false;
    final canAdd =
        !widget.trip.isReadOnly &&
        (_data?.eligibleMembers.any((member) => member.isCurrentUser) ?? false);

    final screen = Scaffold(
      backgroundColor: AppColors.white,
      appBar: _selecting
          ? TripSubTopBar(
              title: '${_selectedIds.length} selected',
              leadingIcon: Iconsax.close_circle,
              titleColor: AppColors.primaryOrange,
              onBack: _closeSelection,
              actions: [
                AppButton(
                  text: allSelected ? 'Deselect All' : 'Select All',
                  isFullWidth: false,
                  variant: AppButtonVariant.secondary,
                  size: AppButtonSize.small,
                  onPressed: _deleting
                      ? null
                      : () => setState(() {
                          if (allSelected) {
                            _selectedIds.clear();
                          } else {
                            _selectedIds.addAll(selectable);
                          }
                        }),
                ),
              ],
            )
          : const TripSubTopBar(title: 'View Expenses'),
      bottomNavigationBar: !_selecting
          ? null
          : SafeArea(
              minimum: const EdgeInsets.fromLTRB(16, 8, 16, 20),
              child: AppButton(
                text: 'Delete (${_selectedIds.length})',
                variant: AppButtonVariant.destructive,
                isLoading: _deleting,
                iconLeading: const Icon(Iconsax.trash),
                onPressed: _selectedIds.isEmpty
                    ? null
                    : () => _deleteSelected(visible),
              ),
            ),
      body: SafeArea(
        top: false,
        child: RefreshIndicator(
          onRefresh: () async {
            if (!_selecting) await _load();
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 28),
            children: [
              IgnorePointer(
                ignoring: _selecting,
                child: Opacity(
                  opacity: _selecting ? 0.5 : 1,
                  child: TripDayStepperHeader(
                    currentDay: _selectedDay,
                    totalDays: widget.trip.totalDays,
                    dateSubtitle: daySubtitle,
                    previousIcon: Iconsax.arrow_left_2,
                    nextIcon: Iconsax.arrow_right_3,
                    onDayChanged: (day) => setState(() {
                      _selectedDay = day;
                      _showUnassigned = false;
                      _categoryFilter = null;
                    }),
                  ),
                ),
              ),
              if (hasUnassigned)
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilterChip(
                    label: const Text('No day assigned'),
                    selected: _showUnassigned,
                    onSelected: _selecting
                        ? null
                        : (selected) => setState(() {
                            _showUnassigned = selected;
                            _categoryFilter = null;
                          }),
                  ),
                ),
              SizedBox(height: dayExpenses.isEmpty ? 24 : 18),
              if (_loading)
                const Center(child: CircularProgressIndicator())
              else if (_loadError != null) ...[
                Text(_loadError!, textAlign: TextAlign.center),
                TextButton(onPressed: _load, child: const Text('Retry')),
              ] else if (dayExpenses.isEmpty) ...[
                const SizedBox(height: 66),
                const Center(
                  child: CircleAvatar(
                    radius: 86.5,
                    backgroundColor: AppColors.primaryOrange,
                    child: AppIcon(
                      Iconsax.wallet_25,
                      size: 98,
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
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 285),
                    child: Text(
                      requiresMigration && !widget.trip.isReadOnly
                          ? 'Adding expenses requires a database update.'
                          : !canAdd
                          ? 'No expenses were recorded here.'
                          : 'Keep track of your trip spending by adding your first expense.',
                      textAlign: TextAlign.center,
                      style: AppTypography.bodyMedium.copyWith(
                        color: AppColors.black,
                        fontSize: 14,
                        height: 1.25,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 26),
              ] else ...[
                Opacity(
                  opacity: _selecting ? 0.5 : 1,
                  child: _expenseToolbar(categories, canSelect),
                ),
                const SizedBox(height: 12),
                if (visible.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Center(
                      child: Text('No expenses match this filter.'),
                    ),
                  ),
                for (final expense in visible)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: _ExpenseListCard(
                      expense: expense,
                      selecting: _selecting,
                      selected: _selectedIds.contains(expense.id),
                      onTap: _selecting
                          ? (!expense.canEdit || _deleting
                                ? null
                                : () => _toggleSelection(expense.id))
                          : () => _openExpense(expense),
                    ),
                  ),
              ],
              if (!_loading && _loadError == null && canAdd && !_selecting)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: dayExpenses.isNotEmpty
                      ? DashedAddExpenseButton(onTap: _addExpense)
                      : AppButton(
                          text: 'Add Expense',
                          variant: AppButtonVariant.secondary,
                          size: AppButtonSize.small,
                          customHeight: 46,
                          borderRadius: 15,
                          iconLeading: const Icon(Iconsax.add, size: 20),
                          onPressed: _addExpense,
                        ),
                ),
            ],
          ),
        ),
      ),
    );
    return PopScope(
      canPop: !_selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _selecting) _closeSelection();
      },
      child: screen,
    );
  }
}

class _ExpenseListCard extends StatelessWidget {
  final TripExpenseItem expense;
  final VoidCallback? onTap;
  final bool selecting;
  final bool selected;

  const _ExpenseListCard({
    required this.expense,
    required this.onTap,
    required this.selecting,
    required this.selected,
  });

  @override
  Widget build(BuildContext context) {
    final locked = selecting && !expense.canEdit;
    final category =
        ExpenseCategoryX.fromLabel(expense.category) ?? ExpenseCategory.other;

    return Semantics(
      selected: selecting ? selected : null,
      child: Opacity(
        opacity: locked ? 0.55 : 1,
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: locked ? AppColors.secondaryLight : AppColors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppColors.secondaryDark, width: 2.0),
              boxShadow: kTripHardShadow,
            ),
            child: Row(
              children: [
                Container(
                  width: 80,
                  height: 80,
                  decoration: BoxDecoration(
                    color: AppColors.primaryOrange,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Center(
                    child: AppIcon(
                      category.icon,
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
                Icon(
                  locked
                      ? Iconsax.lock_15
                      : selected
                      ? Iconsax.close_circle5
                      : selecting
                      ? Iconsax.tick_square
                      : Iconsax.arrow_right_3,
                  color: selected
                      ? AppColors.primaryOrange
                      : AppColors.secondaryDark,
                  size: 22,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
