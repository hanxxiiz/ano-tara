import 'package:flutter/material.dart';
import '../../components/atoms/app_button.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/app_typography.dart';
import '../../widgets/expense_widgets.dart';
import 'add_expense_category_screen.dart';

/// Success confirmation screen shown after adding an expense.
/// Matches Figma "10.07 · Add expense — success.png".
class ExpenseAddedSuccessScreen extends StatelessWidget {
  final String expenseTitle;
  final int dayIndex;

  const ExpenseAddedSuccessScreen({
    super.key,
    required this.expenseTitle,
    required this.dayIndex,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.white,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(
            children: [
              const Spacer(flex: 3),
              Container(
                width: 176,
                height: 176,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                  color: AppColors.primaryOrange,
                  shape: BoxShape.circle,
                ),
                child: const ExpenseWalletGlyph(
                  size: 98,
                  showPlusBadge: true,
                ),
              ),
              const SizedBox(height: 26),
              Text(
                'Expense Added!',
                style: AppTypography.h2.copyWith(
                  color: AppColors.secondaryDark,
                  fontWeight: FontWeight.w800,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                '$expenseTitle has been added to your trip expenses.',
                style: AppTypography.bodyMedium.copyWith(
                  color: AppColors.carla,
                  height: 1.45,
                ),
                textAlign: TextAlign.center,
              ),
              const Spacer(flex: 3),
              AppButton(
                text: 'Add More',
                variant: AppButtonVariant.primaryNavy,
                borderRadius: 18,
                onPressed: () {
                  Navigator.of(context).pushReplacement(
                    MaterialPageRoute(
                      builder: (_) =>
                          AddExpenseCategoryScreen(dayIndex: dayIndex),
                    ),
                  );
                },
              ),
              const SizedBox(height: 14),
              AppButton(
                text: 'View Expenses',
                variant: AppButtonVariant.secondary,
                borderRadius: 18,
                onPressed: () {
                  // Pop back to ViewExpensesScreen
                  Navigator.of(context).popUntil((route) {
                    return route.isFirst ||
                        route.settings.name == '/expenses';
                  });
                },
              ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }
}
