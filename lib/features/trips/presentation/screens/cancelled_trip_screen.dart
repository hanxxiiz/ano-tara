import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../components/atoms/app_button.dart';
import '../../../../components/atoms/app_icon.dart';
import '../../../../components/atoms/app_input_field.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_typography.dart';
import '../../data/trip_expense_repository.dart';
import '../../domain/trip_view_models.dart';
import '../widgets/trip_card_widgets.dart';
import '../widgets/historical_trip_layout.dart';

class CancelledTripScreen extends StatefulWidget {
  const CancelledTripScreen({
    super.key,
    required this.trip,
    this.canManage = true,
    this.showBackButton = false,
    this.expenseRepository,
    this.onDelete,
    this.onReasonChanged,
  });

  final TripDetailData trip;
  final bool canManage;
  final bool showBackButton;
  final TripExpenseRepository? expenseRepository;
  final Future<bool> Function()? onDelete;
  final Future<bool> Function(String reason)? onReasonChanged;

  @override
  State<CancelledTripScreen> createState() => _CancelledTripScreenState();
}

class _CancelledTripScreenState extends State<CancelledTripScreen> {
  late String _cancellationReason =
      widget.trip.cancellationReason ?? 'No reason provided.';

  @override
  Widget build(BuildContext context) => HistoricalTripLayout(
    trip: widget.trip,
    canManage: widget.canManage,
    showBackButton: widget.showBackButton,
    expenseRepository: widget.expenseRepository,
    onDelete: widget.onDelete,
    statusCard: const SizedBox.shrink(),
    statusCardBuilder: (hasExpenses, onViewExpenses) =>
        _buildStatusCard(hasExpenses, onViewExpenses),
  );

  void _showEditCancellationReasonModal() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) {
        return _EditCancellationReasonSheet(
          initialReason: _cancellationReason,
          onSave: (updated) async {
            final next = updated.isEmpty ? 'No reason provided.' : updated;
            final ok =
                await (widget.onReasonChanged?.call(next) ??
                    Future.value(true));
            if (!ok || !mounted) return;
            setState(() => _cancellationReason = next);
          },
        );
      },
    );
  }

  /// Cancelled Trip Banner & Reason Card matching Figma 11.10 (strictly non-editable).
  Widget _buildStatusCard(bool hasExpenses, VoidCallback onViewExpenses) {
    final trip = widget.trip;
    return Container(
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.secondaryDark, width: 2.0),
        boxShadow: kTripHardShadow,
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Orange Header Strip: "TRIP CANCELLED / This trip is off"
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            color: AppColors.primaryOrange,
            child: Row(
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: const BoxDecoration(
                    color: AppColors.white,
                    shape: BoxShape.circle,
                  ),
                  child: const Center(
                    child: Icon(
                      Icons.close_rounded,
                      color: AppColors.primaryOrange,
                      size: 20,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'TRIP CANCELLED',
                        style: AppTypography.caption.copyWith(
                          color: AppColors.white.withValues(alpha: 0.9),
                          fontWeight: FontWeight.w700,
                          fontSize: 10.5,
                          letterSpacing: 0.5,
                        ),
                      ),
                      Text(
                        'This trip is off',
                        style: AppTypography.h3.copyWith(
                          color: AppColors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 20,
                          height: 1.15,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                if (widget.canManage)
                  GestureDetector(
                    key: const Key('edit_cancelled_announcement_button'),
                    onTap: _showEditCancellationReasonModal,
                    child: Tooltip(
                      message: 'Edit Cancellation Reason',
                      child: Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: AppColors.white,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: AppColors.secondaryDark,
                            width: 1.6,
                          ),
                          boxShadow: kTripSmallHardShadow,
                        ),
                        child: const Center(
                          child: Icon(
                            Iconsax.edit_2,
                            color: AppColors.secondaryDark,
                            size: 18,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const Divider(
            height: 1.8,
            thickness: 1.8,
            color: AppColors.secondaryDark,
          ),

          // Cancellation Details Body (read-only: no Edit button)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Iconsax.user,
                      color: AppColors.secondaryDark,
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        trip.cancelledByText ?? 'Trip was cancelled',
                        style: AppTypography.titleMedium.copyWith(
                          color: AppColors.secondaryDark,
                          fontWeight: FontWeight.w700,
                          fontSize: 13.5,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // REASON Read-only Box
                Container(
                  width: double.infinity,
                  constraints: const BoxConstraints(minHeight: 74),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: AppColors.secondaryDark,
                      width: 1.6,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'REASON',
                        style: AppTypography.caption.copyWith(
                          color: AppColors.shayne,
                          fontWeight: FontWeight.w700,
                          fontSize: 9.5,
                          letterSpacing: 0.5,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _cancellationReason,
                        style: AppTypography.bodyMedium.copyWith(
                          color: AppColors.secondaryDark,
                          fontSize: 13.5,
                        ),
                      ),
                    ],
                  ),
                ),
                if (hasExpenses) ...[
                  const SizedBox(height: 14),

                  // Soft Peach "Existing Expenses" Callout
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFBE1DA),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const AppIcon(
                              Iconsax.warning_25,
                              color: AppColors.primaryOrange,
                              size: 18,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'Existing Expenses',
                              style: AppTypography.titleMedium.copyWith(
                                color: AppColors.primaryOrange,
                                fontWeight: FontWeight.w800,
                                fontSize: 13.5,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'This trip has been cancelled, but any recorded expenses will remain accessible. Please review and settle any outstanding balances.',
                          style: AppTypography.bodySmall.copyWith(
                            color: AppColors.secondaryDark,
                            fontSize: 12,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  AppButton(
                    text: 'View Expenses',
                    variant: AppButtonVariant.primaryOrange,
                    customHeight: 48,
                    borderRadius: 14,
                    iconLeading: const Icon(
                      Iconsax.wallet_2,
                      color: AppColors.white,
                      size: 20,
                    ),
                    onPressed: onViewExpenses,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _EditCancellationReasonSheet extends StatefulWidget {
  final String initialReason;
  final ValueChanged<String> onSave;

  const _EditCancellationReasonSheet({
    required this.initialReason,
    required this.onSave,
  });

  @override
  State<_EditCancellationReasonSheet> createState() =>
      _EditCancellationReasonSheetState();
}

class _EditCancellationReasonSheetState
    extends State<_EditCancellationReasonSheet> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialReason);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _closeSheet() {
    FocusScope.of(context).unfocus();
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Container(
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
          child: SingleChildScrollView(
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
                        'Edit Cancellation Reason',
                        style: AppTypography.h4.copyWith(
                          color: AppColors.secondaryDark,
                          fontWeight: FontWeight.w800,
                          fontSize: 19,
                        ),
                      ),
                    ),
                    TripModalCloseButton(onTap: _closeSheet),
                  ],
                ),
                const SizedBox(height: 14),
                AppInputField(
                  label: 'Reason',
                  hint: 'Enter cancellation reason...',
                  controller: _controller,
                  minLines: 3,
                  maxLines: 5,
                ),
                const SizedBox(height: 20),
                AppButton(
                  text: 'Save Changes',
                  variant: AppButtonVariant.primaryNavy,
                  borderRadius: 16,
                  onPressed: () {
                    final updated = _controller.text.trim();
                    FocusScope.of(context).unfocus();
                    widget.onSave(updated);
                    Navigator.of(context).pop();
                  },
                ),
                const SizedBox(height: 10),
                AppButton(
                  text: 'Cancel',
                  variant: AppButtonVariant.secondary,
                  borderRadius: 16,
                  onPressed: _closeSheet,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
