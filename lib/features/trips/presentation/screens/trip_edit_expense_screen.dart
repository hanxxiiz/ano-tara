import 'package:flutter/material.dart';
import '../../../../models/expense_models.dart';
import '../../data/trip_expense_repository.dart';
import 'package:flutter/services.dart';
import 'package:iconsax/iconsax.dart';
import '../../../../components/atoms/app_avatar.dart';
import '../../../../components/atoms/app_button.dart';
import '../../../../components/atoms/app_icon.dart';
import '../../../../components/atoms/app_input_field.dart';
import '../../../../components/molecules/app_dropdown_field.dart';
import '../../../../components/molecules/app_segmented_tabs.dart';
import '../../../../components/organisms/app_bottom_navigation.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_typography.dart';
import '../../domain/trip_view_models.dart';
import '../widgets/trip_card_widgets.dart';

/// Result returned from [TripEditExpenseScreen].
class TripEditExpenseResult {
  final TripExpenseItem? updatedExpense;
  final bool isDeleted;

  const TripEditExpenseResult._({this.updatedExpense, this.isDeleted = false});

  factory TripEditExpenseResult.updated(TripExpenseItem expense) =>
      TripEditExpenseResult._(updatedExpense: expense);

  factory TripEditExpenseResult.deleted() =>
      const TripEditExpenseResult._(isDeleted: true);
}

enum _ExpenseSplitMethod {
  equal,
  custom;

  String get label {
    switch (this) {
      case _ExpenseSplitMethod.equal:
        return 'Split Equally';
      case _ExpenseSplitMethod.custom:
        return 'Custom Split';
    }
  }
}

/// Edit Expense screen matching Figma 10.05 (Custom Split), 10.06 (Equal Split),
/// and the Expense "Add Members" modal:
/// - Expense Details header & subtitle
/// - Title, Amount, and Paid by fields
/// - "Split among" circular member avatar row with "+ Add" action
/// - "Split method" segmented toggle ("Split Equally" vs "Custom Split")
/// - Yellow-header member split card (read-only equal share vs custom amount inputs with static ₱ sign)
/// - Side-by-side Orange "Assigned" & "Remaining" summary cards when Custom Split is active
/// - Primary Navy CTA + Secondary Cancel CTA + Bottom Navigation Bar
class TripEditExpenseScreen extends StatefulWidget {
  final TripExpenseItem expense;
  final int totalDays;
  final List<TripExpenseSettlement>? availableTripMembers;
  final bool isNew;
  final Future<void> Function(TripExpenseItem)? onSave;

  const TripEditExpenseScreen({
    super.key,
    required this.expense,
    this.totalDays = 3,
    this.availableTripMembers,
    this.isNew = false,
    this.onSave,
  });

  @override
  State<TripEditExpenseScreen> createState() => _TripEditExpenseScreenState();
}

class _TripEditExpenseScreenState extends State<TripEditExpenseScreen> {
  late final TextEditingController _titleController;
  late final TextEditingController _amountController;
  late String _selectedPayerLabel;
  late List<TripExpenseSettlement> _allMembers;
  late Set<String> _splitBarMemberIds;
  late Map<String, bool> _includedMap;
  late Map<String, TextEditingController> _customAmountControllers;
  late List<String> _payerDropdownItems;
  late Map<String, TripExpenseSettlement> _payerOptions;
  late int _dayNumber;
  late String _category;
  bool _saving = false;
  String? _saveError;
  bool _isCustomSplit = false;

  String? _splitError;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.expense.title);
    _amountController = TextEditingController(
      text: widget.isNew ? '' : widget.expense.totalAmount.toStringAsFixed(2),
    );

    final pool = widget.availableTripMembers ?? widget.expense.settlements;
    final initial = {
      for (final member in widget.expense.settlements) member.id: member,
    };
    _allMembers = [for (final member in pool) initial[member.id] ?? member];
    _splitBarMemberIds = _allMembers
        .where((member) => initial.containsKey(member.id))
        .map((member) => member.id)
        .toSet();
    _includedMap = {
      for (final member in _allMembers)
        member.id: initial.containsKey(member.id),
    };
    _customAmountControllers = {
      for (final member in _allMembers)
        member.id: TextEditingController(
          text: widget.isNew || !initial.containsKey(member.id)
              ? ''
              : member.amount.toStringAsFixed(2),
        ),
    };
    _payerOptions = {};
    for (final member in _allMembers) {
      final name = member.displayName;
      final label = _allMembers.where((m) => m.displayName == name).length == 1
          ? name
          : '$name (${member.username?.isNotEmpty == true ? member.handle : member.id})';
      _payerOptions[label] = member;
    }
    _payerDropdownItems = _payerOptions.keys.toList();
    _selectedPayerLabel =
        _payerOptions.entries
            .where(
              (entry) => widget.expense.paidById == null
                  ? entry.value.memberName == widget.expense.paidByName
                  : entry.value.id == widget.expense.paidById,
            )
            .firstOrNull
            ?.key ??
        '';
    _isCustomSplit = widget.expense.isCustomSplit;
    _dayNumber = widget.expense.dayNumber <= widget.totalDays
        ? widget.expense.dayNumber
        : 0;
    _category = widget.expense.category;
  }

  @override
  void dispose() {
    _titleController.dispose();
    _amountController.dispose();
    for (final controller in _customAmountControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  int? _parseCents(String input) {
    final match = RegExp(
      r'^(\d{1,10})(?:\.(\d{0,2}))?$',
    ).firstMatch(input.trim());
    if (match == null) return null;
    return int.parse(match[1]!) * 100 +
        int.parse((match[2] ?? '').padRight(2, '0'));
  }

  int? get _totalCents => _parseCents(_amountController.text);
  double get _parsedTotalAmount => (_totalCents ?? 0) / 100;

  List<TripExpenseSettlement> get _includedMembers =>
      _allMembers.where((m) => _includedMap[m.id] == true).toList();

  List<TripExpenseSettlement> get _availableToAddMembers =>
      _allMembers.where((m) => _includedMap[m.id] != true).toList();

  int? _memberCents(String id) =>
      _parseCents(_customAmountControllers[id]!.text);

  int get _assignedCents => _includedMembers.fold(
    0,
    (sum, member) => sum + (_memberCents(member.id) ?? 0),
  );

  String? get _titleError =>
      _titleController.text.trim().isEmpty ||
          _titleController.text.trim().runes.length > 160
      ? 'Enter an expense title of up to 160 characters.'
      : null;

  String? get _amountError => (_totalCents ?? 0) <= 0
      ? 'Enter a positive amount with up to two decimal places.'
      : null;

  String? get _validationError {
    if (!_payerOptions.containsKey(_selectedPayerLabel)) {
      return 'Select a trip member as payer.';
    }
    if (_category.trim().isEmpty || _category.runes.length > 80) {
      return 'Choose an expense category.';
    }
    final included = _includedMembers;
    if (included.isEmpty || included.length > 100) {
      return 'Select between 1 and 100 trip members.';
    }
    if (_isCustomSplit) {
      if (included.any((member) => _memberCents(member.id) == null)) {
        return 'Enter a valid amount for each share. Enter 0 for a zero share.';
      }
      if (_assignedCents != _totalCents) {
        return 'Custom shares must add up to the expense total.';
      }
    }
    return null;
  }

  String _formatPeso(double value) => '₱${value.toStringAsFixed(2)}';

  Map<String, double> get _equalShares {
    final ids = _includedMembers.map((member) => member.id).toList()..sort();
    return computeEqualSplit(_parsedTotalAmount, ids);
  }

  void _syncEqualControllers() {
    for (final share in _equalShares.entries) {
      _customAmountControllers[share.key]!.text = share.value.toStringAsFixed(
        2,
      );
    }
  }

  void _toggleMemberInclusion(TripExpenseSettlement member) {
    final currentlyIncluded = _includedMap[member.id] == true;
    if (currentlyIncluded && _includedMembers.length <= 1) {
      setState(() {
        _splitError = 'At least one member must be included in the split.';
      });
      return;
    }
    setState(() {
      _includedMap[member.id] = !currentlyIncluded;
      _splitError = null;
      if (!_isCustomSplit) {
        _syncEqualControllers();
      }
    });
  }

  void _addSelectedMembers(Set<String> memberIds) {
    if (memberIds.isEmpty) return;
    setState(() {
      for (final id in memberIds) {
        _includedMap[id] = true;
        _splitBarMemberIds.add(id);
      }
      _splitError = null;
      if (!_isCustomSplit) {
        _syncEqualControllers();
      }
    });
  }

  Future<void> _showManageSplitMembersModal() async {
    final selectedIds = await showModalBottomSheet<Set<String>>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) =>
          _AddExpenseMembersSheet(availableMembers: _availableToAddMembers),
    );

    if (!mounted || selectedIds == null || selectedIds.isEmpty) return;
    _addSelectedMembers(selectedIds);
  }

  Future<void> _saveChanges() async {
    if (_saving ||
        _titleError != null ||
        _amountError != null ||
        _validationError != null) {
      return;
    }
    final payer = _payerOptions[_selectedPayerLabel]!;
    final equalShares = _equalShares;
    final updated = widget.expense.copyWith(
      title: _titleController.text.trim(),
      totalAmount: _parsedTotalAmount,
      category: _category,
      dayNumber: _dayNumber,
      paidById: payer.id,
      paidByName: payer.memberName,
      isPaidByYou: payer.isCurrentUser,
      isCustomSplit: _isCustomSplit,
      settlements: [
        for (final member in _includedMembers)
          member.copyWith(
            amount: _isCustomSplit
                ? _memberCents(member.id)! / 100
                : equalShares[member.id]!,
            isPaidAtPurchase: member.id == payer.id,
          ),
      ],
    );

    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      await widget.onSave?.call(updated);
      if (!mounted) return;
      setState(() => _saving = false);
      Navigator.of(context).pop(TripEditExpenseResult.updated(updated));
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveError = tripExpenseError(
          error,
          'Could not save the expense. Please try again.',
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final included = _includedMembers;
    final equalShares = _equalShares;
    final message = _saveError ?? _splitError ?? _validationError;

    final previewMembers = _allMembers
        .where((m) => _splitBarMemberIds.contains(m.id))
        .toList();

    final screen = Scaffold(
      backgroundColor: AppColors.white,
      appBar: TripSubTopBar(
        title: widget.isNew ? 'Add Expense' : 'Edit Expense',
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 28),
          children: [
            // Section Heading & Subtitle
            Text(
              'Expense Details',
              style: AppTypography.h4.copyWith(
                color: AppColors.secondaryDark,
                fontWeight: FontWeight.w800,
                fontSize: 19,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Enter the expense information and choose how you want to split it.',
              style: AppTypography.bodySmall.copyWith(
                color: AppColors.secondaryDark,
                fontWeight: FontWeight.w600,
                fontSize: 13,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 18),

            // Title Input
            AppInputField(
              label: 'Title',
              hint: 'Enter expense title',
              controller: _titleController,
              errorText: _titleController.text.isEmpty ? null : _titleError,
              onChanged: (_) => setState(() => _saveError = null),
            ),
            const SizedBox(height: 16),

            // Amount Input
            AppInputField(
              label: 'Amount',
              hint: '0.00',
              controller: _amountController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              errorText: _amountController.text.isEmpty ? null : _amountError,
              onChanged: (val) {
                setState(() {
                  _saveError = null;
                  _splitError = null;
                  if (!_isCustomSplit) {
                    _syncEqualControllers();
                  }
                });
              },
            ),
            const SizedBox(height: 16),

            // Paid by Dropdown
            AppDropdownField(
              label: 'Paid by',
              hintText: 'Select who paid',
              selectedValue: _selectedPayerLabel.isEmpty
                  ? null
                  : _selectedPayerLabel,
              items: _payerDropdownItems,
              onChanged: (val) {
                if (val != null) {
                  setState(() => _selectedPayerLabel = val);
                }
              },
            ),
            const SizedBox(height: 18),

            // Split among Avatar Row
            Text(
              'Split among',
              style: AppTypography.caption.copyWith(
                color: AppColors.secondaryDark,
                fontWeight: FontWeight.w700,
                fontSize: 12.5,
              ),
            ),
            const SizedBox(height: 10),
            if (previewMembers.length <= 4)
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (final member in previewMembers)
                    _SplitAmongMemberToken(
                      label: member.isCurrentUser
                          ? 'You'
                          : member.memberName.split(' ').first,
                      isIncluded: _includedMap[member.id] == true,
                      onTap: () => _toggleMemberInclusion(member),
                    ),
                  _SplitAmongAddToken(onTap: _showManageSplitMembersModal),
                ],
              )
            else
              Row(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final member in previewMembers) ...[
                            _SplitAmongMemberToken(
                              label: member.isCurrentUser
                                  ? 'You'
                                  : member.memberName.split(' ').first,
                              isIncluded: _includedMap[member.id] == true,
                              onTap: () => _toggleMemberInclusion(member),
                            ),
                            const SizedBox(width: 14),
                          ],
                        ],
                      ),
                    ),
                  ),
                  _SplitAmongAddToken(onTap: _showManageSplitMembersModal),
                ],
              ),
            const SizedBox(height: 18),

            // Split method Segmented Toggle ("Split Equally" | "Custom Split")
            Text(
              'Split method',
              style: AppTypography.caption.copyWith(
                color: AppColors.secondaryDark,
                fontWeight: FontWeight.w700,
                fontSize: 12.5,
              ),
            ),
            const SizedBox(height: 8),
            AppSegmentedTabs<_ExpenseSplitMethod>(
              key: const Key('split_method_tabs'),
              height: 40,
              tabs: _ExpenseSplitMethod.values,
              selectedTab: _isCustomSplit
                  ? _ExpenseSplitMethod.custom
                  : _ExpenseSplitMethod.equal,
              labelBuilder: (tab) => tab.label,
              onTabChanged: (tab) {
                setState(() {
                  _isCustomSplit = tab == _ExpenseSplitMethod.custom;
                  _splitError = null;
                  if (!_isCustomSplit) {
                    _syncEqualControllers();
                  }
                });
              },
            ),
            const SizedBox(height: 18),

            // Member Split Table Card with Yellow Top Header Strip
            Container(
              decoration: BoxDecoration(
                color: AppColors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppColors.secondaryDark, width: 2.0),
                boxShadow: kTripHardShadow,
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  // Solid Yellow Top Header Strip matching Figma 10.05 & 10.06
                  Container(
                    height: 44,
                    width: double.infinity,
                    decoration: const BoxDecoration(
                      color: AppColors.semanticYellow,
                      border: Border(
                        bottom: BorderSide(
                          color: AppColors.secondaryDark,
                          width: 1.8,
                        ),
                      ),
                    ),
                  ),
                  for (int i = 0; i < included.length; i++) ...[
                    _MemberSplitTableRow(
                      member: included[i],
                      isCustomSplit: _isCustomSplit,
                      equalShareAmount: equalShares[included[i].id] ?? 0,
                      controller: _customAmountControllers[included[i].id]!,
                      onAmountChanged: (_) {
                        setState(() => _splitError = null);
                      },
                    ),
                    if (i < included.length - 1)
                      const Divider(
                        height: 1,
                        thickness: 1,
                        color: AppColors.borderLight,
                      ),
                  ],
                ],
              ),
            ),

            // Side-by-side Orange "Assigned" and "Remaining" Cards in Custom Split Mode (10.05)
            if (_isCustomSplit) ...[
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: _OrangeSplitSummaryCard(
                      label: 'Assigned',
                      amountText: _formatPeso(_assignedCents / 100),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _OrangeSplitSummaryCard(
                      label: 'Remaining',
                      amountText: _formatPeso(
                        ((_totalCents ?? 0) - _assignedCents) / 100,
                      ),
                    ),
                  ),
                ],
              ),
            ],

            const SizedBox(height: 18),
            if (!widget.isNew) ...[
              AppDropdownField(
                label: 'Category',
                hintText: 'Select a category',
                selectedValue: _category,
                items: {
                  for (final category in ExpenseCategory.values) category.label,
                  _category,
                }.toList(),
                onChanged: (value) {
                  if (value != null) setState(() => _category = value);
                },
              ),
              const SizedBox(height: 16),
            ],
            AppDropdownField(
              label: 'Trip day',
              hintText: 'Select a trip day',
              selectedValue: _dayNumber == 0
                  ? 'No day assigned'
                  : 'Day $_dayNumber',
              items: [
                'No day assigned',
                for (var day = 1; day <= widget.totalDays; day++) 'Day $day',
              ],
              onChanged: (value) {
                if (value != null) {
                  setState(
                    () => _dayNumber = int.tryParse(value.split(' ').last) ?? 0,
                  );
                }
              },
            ),
            const SizedBox(height: 16),

            if (message != null) ...[
              const SizedBox(height: 12),
              Text(
                message,
                textAlign: TextAlign.center,
                style: AppTypography.bodySmall.copyWith(
                  color: AppColors.primaryOrange,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],

            const SizedBox(height: 22),

            // Primary Navy CTA
            AppButton(
              key: const Key('save_expense_changes_button'),
              text: widget.isNew ? 'Add Expense' : 'Save Changes',
              variant: AppButtonVariant.primaryNavy,
              borderRadius: 16,
              isLoading: _saving,
              onPressed:
                  _titleError == null &&
                      _amountError == null &&
                      _validationError == null
                  ? _saveChanges
                  : null,
            ),
            const SizedBox(height: 12),

            // Secondary Cancel CTA
            AppButton(
              key: const Key('cancel_edit_expense_button'),
              text: 'Cancel',
              variant: AppButtonVariant.secondary,
              borderRadius: 16,
              onPressed: _saving
                  ? null
                  : () => Navigator.of(context).maybePop(),
            ),
          ],
        ),
      ),
      bottomNavigationBar: AbsorbPointer(
        absorbing: _saving,
        child: AppBottomNavigation(currentIndex: 1),
      ),
    );
    return PopScope(canPop: !_saving, child: screen);
  }
}

class _AddExpenseMembersSheet extends StatefulWidget {
  final List<TripExpenseSettlement> availableMembers;

  const _AddExpenseMembersSheet({required this.availableMembers});

  @override
  State<_AddExpenseMembersSheet> createState() =>
      _AddExpenseMembersSheetState();
}

class _AddExpenseMembersSheetState extends State<_AddExpenseMembersSheet> {
  late final TextEditingController _searchController;
  final Set<String> _selectedIds = <String>{};
  String _query = '';

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _close([Set<String>? result]) {
    FocusScope.of(context).unfocus();
    Navigator.of(context).pop(result);
  }

  @override
  Widget build(BuildContext context) {
    final trimmedQuery = _query.trim().toLowerCase();
    final filtered = trimmedQuery.isEmpty
        ? widget.availableMembers
        : widget.availableMembers.where((m) {
            return m.memberName.toLowerCase().contains(trimmedQuery) ||
                m.handle.toLowerCase().contains(trimmedQuery);
          }).toList();

    return LayoutBuilder(
      builder: (context, constraints) {
        final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
        final maxSheetHeight = (constraints.maxHeight - bottomInset - 8).clamp(
          240.0,
          constraints.maxHeight,
        );

        return Padding(
          padding: EdgeInsets.only(bottom: bottomInset),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxSheetHeight),
            child: Container(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
              decoration: const BoxDecoration(
                color: AppColors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
                border: Border(
                  top: BorderSide(color: AppColors.secondaryDark, width: 2.0),
                  left: BorderSide(color: AppColors.secondaryDark, width: 2.0),
                  right: BorderSide(color: AppColors.secondaryDark, width: 2.0),
                ),
              ),
              child: SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Top Handle Bar
                    Center(
                      child: Container(
                        width: 50,
                        height: 4.5,
                        decoration: BoxDecoration(
                          color: AppColors.secondaryDark,
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),

                    // Header Row: "Add Members" + Top-Right "X" Button
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: Text(
                            'Add Members',
                            style: AppTypography.h3.copyWith(
                              color: AppColors.secondaryDark,
                              fontWeight: FontWeight.w800,
                              fontSize: 23,
                              height: 1.15,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        TripModalCloseButton(onTap: _close),
                      ],
                    ),
                    const SizedBox(height: 4),

                    // Full-width Subtitle matching Figma 10.13
                    Text(
                      'Choose trip members to include in this expense.',
                      style: AppTypography.bodySmall.copyWith(
                        color: AppColors.shayne,
                        fontSize: 13,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 14),

                    // White Bordered Search Input ("Search name or username...")
                    Container(
                      height: 48,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      decoration: BoxDecoration(
                        color: AppColors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: AppColors.secondaryDark,
                          width: 1.6,
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Iconsax.search_normal,
                            color: AppColors.secondaryDark,
                            size: 18,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              key: const Key('add_members_search_field'),
                              controller: _searchController,
                              onChanged: (val) => setState(() => _query = val),
                              textAlignVertical: TextAlignVertical.center,
                              style: AppTypography.bodyMedium.copyWith(
                                color: AppColors.secondaryDark,
                                fontSize: 13.5,
                              ),
                              decoration: InputDecoration(
                                isDense: true,
                                filled: false,
                                fillColor: Colors.transparent,
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                disabledBorder: InputBorder.none,
                                errorBorder: InputBorder.none,
                                focusedErrorBorder: InputBorder.none,
                                contentPadding: EdgeInsets.zero,
                                hintText: 'Search name or username...',
                                hintStyle: AppTypography.bodySmall.copyWith(
                                  color: AppColors.shayne,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ),
                          if (_query.isNotEmpty)
                            GestureDetector(
                              onTap: () {
                                _searchController.clear();
                                setState(() => _query = '');
                              },
                              child: const Icon(
                                Iconsax.close_circle,
                                color: AppColors.shayne,
                                size: 18,
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    // "Available to add" & "X selected" Navy Counter Pill
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Available to add',
                          style: AppTypography.titleMedium.copyWith(
                            color: AppColors.secondaryDark,
                            fontWeight: FontWeight.w800,
                            fontSize: 15.5,
                          ),
                        ),
                        Container(
                          key: const Key('add_members_selected_badge'),
                          constraints: const BoxConstraints(minWidth: 98),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.primaryNavy,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: AppColors.secondaryDark,
                              width: 1.5,
                            ),
                          ),
                          child: Text(
                            '${_selectedIds.length} selected',
                            textAlign: TextAlign.center,
                            style: AppTypography.badge.copyWith(
                              color: AppColors.white,
                              fontWeight: FontWeight.w700,
                              fontSize: 11.5,
                              letterSpacing: 0.1,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // Scrollable Member Cards + Peach Notice Banner
                    Flexible(
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (filtered.isEmpty)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 20,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.surfaceLight,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: AppColors.secondaryDark,
                                    width: 1.5,
                                  ),
                                ),
                                child: Center(
                                  child: Text(
                                    widget.availableMembers.isEmpty
                                        ? 'All trip members are already included in this expense.'
                                        : 'No matching trip members found.',
                                    textAlign: TextAlign.center,
                                    style: AppTypography.bodySmall.copyWith(
                                      color: AppColors.carla,
                                      fontSize: 12.5,
                                    ),
                                  ),
                                ),
                              )
                            else
                              for (int i = 0; i < filtered.length; i++) ...[
                                _AddExpenseMemberTile(
                                  member: filtered[i],
                                  isSelected: _selectedIds.contains(
                                    filtered[i].id,
                                  ),
                                  onTap: () {
                                    setState(() {
                                      final id = filtered[i].id;
                                      if (_selectedIds.contains(id)) {
                                        _selectedIds.remove(id);
                                      } else {
                                        _selectedIds.add(id);
                                      }
                                    });
                                  },
                                ),
                                if (i < filtered.length - 1)
                                  const SizedBox(height: 10),
                              ],
                            const SizedBox(height: 14),

                            // Peach Notice Banner ("Only members of this trip can be added.")
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 11,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFADAD0),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 21,
                                    height: 21,
                                    decoration: const BoxDecoration(
                                      color: AppColors.primaryOrange,
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Center(
                                      child: Text(
                                        '!',
                                        style: TextStyle(
                                          color: AppColors.white,
                                          fontSize: 13,
                                          fontWeight: FontWeight.w900,
                                          height: 1.0,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      'Only members of this trip can be added.',
                                      style: AppTypography.bodySmall.copyWith(
                                        color: AppColors.primaryOrange,
                                        fontWeight: FontWeight.w600,
                                        fontSize: 12.5,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Subtle Divider
                    const Divider(
                      height: 1,
                      thickness: 1,
                      color: AppColors.borderLight,
                    ),
                    const SizedBox(height: 14),

                    // Side-by-side Cancel & Add Buttons
                    Row(
                      children: [
                        Expanded(
                          child: AppButton(
                            key: const Key('cancel_add_members_button'),
                            text: 'Cancel',
                            variant: AppButtonVariant.secondary,
                            borderRadius: 16,
                            onPressed: _close,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: AppButton(
                            key: const Key('confirm_add_members_button'),
                            text: 'Add',
                            variant: AppButtonVariant.primaryNavy,
                            borderRadius: 16,
                            onPressed: () =>
                                _close(Set<String>.from(_selectedIds)),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _AddExpenseMemberTile extends StatelessWidget {
  final TripExpenseSettlement member;
  final bool isSelected;
  final VoidCallback onTap;

  const _AddExpenseMemberTile({
    required this.member,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      key: Key('add_member_tile_${member.id}'),
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.primaryNavyLight : AppColors.white,
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: AppColors.secondaryDark, width: 1.7),
        ),
        child: Row(
          children: [
            AppAvatar.singleUser(size: 42),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    member.memberName,
                    style: AppTypography.titleMedium.copyWith(
                      color: AppColors.secondaryDark,
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                      height: 1.2,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    member.handle,
                    style: AppTypography.bodySmall.copyWith(
                      color: AppColors.carla,
                      fontSize: 12,
                      height: 1.2,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Container(
              width: 26,
              height: 26,
              decoration: BoxDecoration(
                color: isSelected
                    ? AppColors.primaryNavyLight
                    : AppColors.white,
                borderRadius: BorderRadius.circular(6.5),
                border: Border.all(color: AppColors.secondaryDark, width: 1.8),
              ),
              child: isSelected
                  ? const Center(
                      child: Icon(
                        Iconsax.tick_circle,
                        size: 18,
                        color: AppColors.secondaryDark,
                      ),
                    )
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}

class _SplitAmongMemberToken extends StatelessWidget {
  final String label;
  final bool isIncluded;
  final VoidCallback onTap;

  const _SplitAmongMemberToken({
    required this.label,
    required this.isIncluded,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Opacity(
        opacity: isIncluded ? 1.0 : 0.45,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 54,
              height: 54,
              decoration: BoxDecoration(
                color: AppColors.semanticYellow,
                shape: BoxShape.circle,
                border: Border.all(color: AppColors.secondaryDark, width: 1.8),
              ),
              child: const Center(
                child: AppIcon(
                  Iconsax.user5,
                  color: AppColors.secondaryDark,
                  size: 24,
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              label,
              style: AppTypography.caption.copyWith(
                color: AppColors.secondaryDark,
                fontWeight: FontWeight.w800,
                fontSize: 12.5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SplitAmongAddToken extends StatelessWidget {
  final VoidCallback onTap;

  const _SplitAmongAddToken({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      key: const Key('split_among_add_button'),
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(
              color: AppColors.primaryOrange,
              shape: BoxShape.circle,
              border: Border.all(color: AppColors.secondaryDark, width: 1.8),
            ),
            child: const Center(
              child: Icon(
                Iconsax.add,
                color: AppColors.secondaryDark,
                size: 24,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Add',
            style: AppTypography.caption.copyWith(
              color: AppColors.secondaryDark,
              fontWeight: FontWeight.w800,
              fontSize: 12.5,
            ),
          ),
        ],
      ),
    );
  }
}

class _MemberSplitTableRow extends StatelessWidget {
  final TripExpenseSettlement member;
  final bool isCustomSplit;
  final double equalShareAmount;
  final TextEditingController controller;
  final ValueChanged<String> onAmountChanged;

  const _MemberSplitTableRow({
    required this.member,
    required this.isCustomSplit,
    required this.equalShareAmount,
    required this.controller,
    required this.onAmountChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          AppAvatar.singleUser(size: 40),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              member.displayName,
              style: AppTypography.titleMedium.copyWith(
                color: AppColors.secondaryDark,
                fontWeight: FontWeight.w800,
                fontSize: 14,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 12),
          if (isCustomSplit)
            Container(
              key: Key('custom_split_input_box_${member.id}'),
              width: 104,
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: AppColors.secondaryLight,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.secondaryDark, width: 1.6),
              ),
              alignment: Alignment.center,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Text(
                    '₱',
                    key: Key('custom_split_peso_prefix_${member.id}'),
                    style: AppTypography.bodySmall.copyWith(
                      color: AppColors.secondaryDark,
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: TextField(
                      key: Key('custom_split_amount_field_${member.id}'),
                      controller: controller,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(
                          RegExp(r'^\d*\.?\d{0,2}'),
                        ),
                      ],
                      textAlign: TextAlign.left,
                      onChanged: onAmountChanged,
                      style: AppTypography.bodySmall.copyWith(
                        color: AppColors.secondaryDark,
                        fontWeight: FontWeight.w600,
                        fontSize: 12.5,
                      ),
                      decoration: InputDecoration(
                        isDense: true,
                        filled: false,
                        fillColor: Colors.transparent,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        disabledBorder: InputBorder.none,
                        errorBorder: InputBorder.none,
                        focusedErrorBorder: InputBorder.none,
                        contentPadding: EdgeInsets.zero,
                        hintText: '0.00',
                        hintStyle: AppTypography.bodySmall.copyWith(
                          color: AppColors.shayne,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            )
          else
            Text(
              '₱${equalShareAmount.toStringAsFixed(2)}',
              style: AppTypography.titleMedium.copyWith(
                color: AppColors.secondaryDark,
                fontWeight: FontWeight.w800,
                fontSize: 15,
              ),
            ),
        ],
      ),
    );
  }
}

class _OrangeSplitSummaryCard extends StatelessWidget {
  final String label;
  final String amountText;

  const _OrangeSplitSummaryCard({
    required this.label,
    required this.amountText,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 16),
      decoration: BoxDecoration(
        color: AppColors.primaryOrange,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.secondaryDark, width: 2.0),
        boxShadow: kTripHardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: AppTypography.caption.copyWith(
              color: AppColors.white,
              fontWeight: FontWeight.w700,
              fontSize: 11.5,
            ),
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              amountText,
              style: AppTypography.h2.copyWith(
                color: AppColors.white,
                fontWeight: FontWeight.w800,
                fontSize: 25,
                height: 1.1,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
