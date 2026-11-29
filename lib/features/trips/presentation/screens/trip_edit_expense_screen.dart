import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';
import '../../../../components/atoms/app_avatar.dart';
import '../../../../components/atoms/app_button.dart';
import '../../../../components/atoms/app_checkbox.dart';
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

  const TripEditExpenseResult._({
    this.updatedExpense,
    this.isDeleted = false,
  });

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

/// Edit Expense screen matching Figma 10.05 (Custom Split) and 10.06 (Equal Split):
/// - Expense Details header & subtitle
/// - Title, Amount, and Paid by fields
/// - "Split among" circular member avatar row with "+ Add" action
/// - "Split method" segmented toggle ("Split Equally" vs "Custom Split")
/// - Yellow-header member split card (read-only equal share vs custom amount inputs)
/// - Side-by-side Orange "Assigned" & "Remaining" summary cards when Custom Split is active
/// - Primary Navy CTA + Secondary Cancel CTA + Bottom Navigation Bar
class TripEditExpenseScreen extends StatefulWidget {
  final TripExpenseItem expense;
  final int totalDays;

  const TripEditExpenseScreen({
    super.key,
    required this.expense,
    this.totalDays = 3,
  });

  @override
  State<TripEditExpenseScreen> createState() => _TripEditExpenseScreenState();
}

class _TripEditExpenseScreenState extends State<TripEditExpenseScreen> {
  late final TextEditingController _titleController;
  late final TextEditingController _amountController;
  late String _selectedPayerLabel;
  late List<TripExpenseSettlement> _allMembers;
  late Map<String, bool> _includedMap;
  late Map<String, TextEditingController> _customAmountControllers;
  late List<String> _payerDropdownItems;
  late Map<String, String> _labelToMemberName;
  bool _isCustomSplit = false;

  String? _titleError;
  String? _amountError;
  String? _splitError;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.expense.title);
    _amountController = TextEditingController(
      text: widget.expense.totalAmount.toStringAsFixed(2),
    );

    _allMembers = List<TripExpenseSettlement>.from(widget.expense.settlements);
    _includedMap = {
      for (final m in _allMembers) m.id: true,
    };
    _customAmountControllers = {
      for (final m in _allMembers)
        m.id: TextEditingController(
          text: 'P${m.amount.toStringAsFixed(2)}',
        ),
    };

    _labelToMemberName = {};
    _payerDropdownItems = [];
    for (final m in _allMembers) {
      final label = m.isCurrentUser ? 'You (${m.memberName})' : m.memberName;
      if (!_payerDropdownItems.contains(label)) {
        _payerDropdownItems.add(label);
        _labelToMemberName[label] = m.memberName;
      }
    }

    final currentPayerName = widget.expense.paidByName;
    final matchingLabel = _labelToMemberName.entries
        .where((e) => e.value == currentPayerName)
        .map((e) => e.key)
        .firstOrNull;

    if (matchingLabel != null) {
      _selectedPayerLabel = matchingLabel;
    } else {
      final fallbackLabel = widget.expense.isPaidByYou
          ? 'You ($currentPayerName)'
          : currentPayerName;
      _payerDropdownItems.insert(0, fallbackLabel);
      _labelToMemberName[fallbackLabel] = currentPayerName;
      _selectedPayerLabel = fallbackLabel;
    }

    _isCustomSplit = _detectCustomSplit(_allMembers);
  }

  bool _detectCustomSplit(List<TripExpenseSettlement> list) {
    if (list.length <= 1) return false;
    final first = list.first.amount;
    return list.any((s) => (s.amount - first).abs() > 0.02);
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

  double get _parsedTotalAmount {
    final cleaned = _amountController.text
        .replaceAll('₱', '')
        .replaceAll('P', '')
        .replaceAll('p', '')
        .replaceAll(',', '')
        .trim();
    return double.tryParse(cleaned) ?? widget.expense.totalAmount;
  }

  List<TripExpenseSettlement> get _includedMembers =>
      _allMembers.where((m) => _includedMap[m.id] == true).toList();

  double _parseMemberCustomAmount(String memberId) {
    final raw = _customAmountControllers[memberId]?.text ?? '';
    final cleaned = raw
        .replaceAll('₱', '')
        .replaceAll('P', '')
        .replaceAll('p', '')
        .replaceAll(',', '')
        .trim();
    return double.tryParse(cleaned) ?? 0.0;
  }

  double get _assignedTotal {
    if (!_isCustomSplit) {
      return _includedMembers.isEmpty ? 0.0 : _parsedTotalAmount;
    }
    double sum = 0.0;
    for (final m in _includedMembers) {
      sum += _parseMemberCustomAmount(m.id);
    }
    return sum;
  }

  double get _remainingAmount => _parsedTotalAmount - _assignedTotal;

  void _syncEqualControllers(double total) {
    final included = _includedMembers;
    if (included.isEmpty || total <= 0) return;
    final share = double.parse((total / included.length).toStringAsFixed(2));
    double running = 0.0;
    for (int i = 0; i < included.length; i++) {
      final isLast = i == included.length - 1;
      final amt = isLast
          ? double.parse((total - running).toStringAsFixed(2))
          : share;
      running += amt;
      _customAmountControllers[included[i].id]?.text =
          'P${amt.toStringAsFixed(2)}';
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
        _syncEqualControllers(_parsedTotalAmount);
      }
    });
  }

  void _showManageSplitMembersModal() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Container(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
              decoration: const BoxDecoration(
                color: AppColors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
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
                    Center(
                      child: Container(
                        width: 44,
                        height: 4.5,
                        decoration: BoxDecoration(
                          color: AppColors.secondaryDark,
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Split Among Members',
                            style: AppTypography.h4.copyWith(
                              color: AppColors.secondaryDark,
                              fontWeight: FontWeight.w800,
                              fontSize: 19,
                            ),
                          ),
                        ),
                        TripModalCloseButton(
                          onTap: () => Navigator.of(ctx).pop(),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    ..._allMembers.map((member) {
                      final isChecked = _includedMap[member.id] == true;
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Row(
                          children: [
                            AppCheckbox(
                              size: AppCheckboxSize.mini,
                              value: isChecked,
                              onChanged: (_) {
                                _toggleMemberInclusion(member);
                                setModalState(() {});
                              },
                            ),
                            const SizedBox(width: 8),
                            AppAvatar.singleUser(size: 36),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                member.displayName,
                                style: AppTypography.titleMedium.copyWith(
                                  color: AppColors.secondaryDark,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    }),
                    const SizedBox(height: 16),
                    AppButton(
                      text: 'Done',
                      variant: AppButtonVariant.primaryNavy,
                      borderRadius: 16,
                      onPressed: () => Navigator.of(ctx).pop(),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _saveChanges() {
    final title = _titleController.text.trim();
    final amountText = _amountController.text
        .replaceAll('₱', '')
        .replaceAll('P', '')
        .replaceAll('p', '')
        .replaceAll(',', '')
        .trim();
    final amount = double.tryParse(amountText);

    setState(() {
      _titleError = title.isEmpty ? 'Expense title is required' : null;
      _amountError = (amount == null || amount <= 0)
          ? 'Enter a valid amount greater than 0'
          : null;
      _splitError = null;
    });

    if (_titleError != null || _amountError != null || amount == null) {
      return;
    }

    final included = _includedMembers;
    if (included.isEmpty) {
      setState(() => _splitError = 'Select at least one member.');
      return;
    }

    if (_isCustomSplit && (amount - _assignedTotal).abs() > 0.05) {
      setState(() {
        _splitError =
            'Custom split amounts must total P${amount.toStringAsFixed(2)}.';
      });
      return;
    }

    final selectedPayerName =
        _labelToMemberName[_selectedPayerLabel] ?? widget.expense.paidByName;

    final updatedSettlements = <TripExpenseSettlement>[];
    if (!_isCustomSplit) {
      final share = double.parse((amount / included.length).toStringAsFixed(2));
      double running = 0.0;
      for (int i = 0; i < included.length; i++) {
        final member = included[i];
        final isLast = i == included.length - 1;
        final memberAmount = isLast
            ? double.parse((amount - running).toStringAsFixed(2))
            : share;
        running += memberAmount;
        final isPayer = member.memberName == selectedPayerName;
        updatedSettlements.add(
          member.copyWith(
            amount: memberAmount,
            isPaidAtPurchase: isPayer,
            isSettled:
                isPayer ? true : (member.isPaidAtPurchase ? false : member.isSettled),
          ),
        );
      }
    } else {
      for (final member in included) {
        final memberAmount = _parseMemberCustomAmount(member.id);
        final isPayer = member.memberName == selectedPayerName;
        updatedSettlements.add(
          member.copyWith(
            amount: memberAmount,
            isPaidAtPurchase: isPayer,
            isSettled:
                isPayer ? true : (member.isPaidAtPurchase ? false : member.isSettled),
          ),
        );
      }
    }

    final currentUserName = _allMembers
        .where((s) => s.isCurrentUser)
        .map((s) => s.memberName)
        .firstOrNull;

    final updated = widget.expense.copyWith(
      title: title,
      totalAmount: amount,
      paidByName: selectedPayerName,
      isPaidByYou:
          currentUserName != null && selectedPayerName == currentUserName,
      settlements: updatedSettlements,
    );

    Navigator.of(context).pop(TripEditExpenseResult.updated(updated));
  }

  @override
  Widget build(BuildContext context) {
    final included = _includedMembers;
    final equalShare =
        included.isEmpty ? 0.0 : _parsedTotalAmount / included.length;

    // Show up to 4 member avatars in the "Split among" row + 1 orange "+ Add" circle
    // matching Figma 10.05 & 10.06.
    final previewMembers = _allMembers.take(4).toList();

    return Scaffold(
      backgroundColor: AppColors.white,
      appBar: const TripSubTopBar(title: 'Edit Expense'),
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
              errorText: _titleError,
              onChanged: (_) {
                if (_titleError != null) {
                  setState(() => _titleError = null);
                }
              },
            ),
            const SizedBox(height: 16),

            // Amount Input
            AppInputField(
              label: 'Amount',
              hint: '0.00',
              controller: _amountController,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              errorText: _amountError,
              onChanged: (val) {
                setState(() {
                  _amountError = null;
                  _splitError = null;
                  if (!_isCustomSplit) {
                    _syncEqualControllers(_parsedTotalAmount);
                  }
                });
              },
            ),
            const SizedBox(height: 16),

            // Paid by Dropdown
            AppDropdownField(
              label: 'Paid by',
              hintText: 'Select who paid',
              selectedValue: _selectedPayerLabel,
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
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (final member in previewMembers)
                  _SplitAmongMemberToken(
                    label: member.isCurrentUser ? 'You' : member.memberName,
                    isIncluded: _includedMap[member.id] == true,
                    onTap: () => _toggleMemberInclusion(member),
                  ),
                _SplitAmongAddToken(
                  onTap: _showManageSplitMembersModal,
                ),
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
                    _syncEqualControllers(_parsedTotalAmount);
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
                border: Border.all(
                  color: AppColors.secondaryDark,
                  width: 2.0,
                ),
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
                      equalShareAmount: equalShare,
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
                      amountText: 'P${_assignedTotal.toStringAsFixed(2)}',
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _OrangeSplitSummaryCard(
                      label: 'Remaining',
                      amountText: 'P${_remainingAmount.toStringAsFixed(2)}',
                    ),
                  ),
                ],
              ),
            ],

            if (_splitError != null) ...[
              const SizedBox(height: 12),
              Text(
                _splitError!,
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
              text: 'Save Changes',
              variant: AppButtonVariant.primaryNavy,
              borderRadius: 16,
              onPressed: _saveChanges,
            ),
            const SizedBox(height: 12),

            // Secondary Cancel CTA
            AppButton(
              key: const Key('cancel_edit_expense_button'),
              text: 'Cancel',
              variant: AppButtonVariant.secondary,
              borderRadius: 16,
              onPressed: () => Navigator.of(context).maybePop(),
            ),
          ],
        ),
      ),
      bottomNavigationBar: AppBottomNavigation(
        currentIndex: 1,
        onTabSelected: (index) {
          if (index == 1) return;
          Navigator.of(context).popUntil((route) => route.isFirst);
        },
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
                border: Border.all(
                  color: AppColors.secondaryDark,
                  width: 1.8,
                ),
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

  const _SplitAmongAddToken({
    required this.onTap,
  });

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
              border: Border.all(
                color: AppColors.secondaryDark,
                width: 1.8,
              ),
            ),
            child: const Center(
              child: Icon(
                Icons.add_rounded,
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
              width: 96,
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: AppColors.secondaryLight,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: AppColors.secondaryDark,
                  width: 1.6,
                ),
              ),
              alignment: Alignment.center,
              child: TextField(
                controller: controller,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                textAlign: TextAlign.center,
                onChanged: onAmountChanged,
                style: AppTypography.bodySmall.copyWith(
                  color: AppColors.secondaryDark,
                  fontWeight: FontWeight.w600,
                  fontSize: 12.5,
                ),
                decoration: const InputDecoration(
                  isDense: true,
                  border: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                  hintText: '______',
                ),
              ),
            )
          else
            Text(
              'P${equalShareAmount.toStringAsFixed(2)}',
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
        border: Border.all(
          color: AppColors.secondaryDark,
          width: 2.0,
        ),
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
