import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';
import '../../components/atoms/app_button.dart';
import '../../components/atoms/app_icon.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/app_typography.dart';
import '../../models/expense_models.dart';
import '../../widgets/expense_widgets.dart';
import 'expense_form_screen.dart';

/// Step 1 of Add Expense flow: select expense category.
/// Matches Figma "10.04 · Add expense — select expense category.png".
class AddExpenseCategoryScreen extends StatefulWidget {
  final int dayIndex;
  final bool returnSelection;

  const AddExpenseCategoryScreen({super.key, required this.dayIndex})
    : returnSelection = false;

  const AddExpenseCategoryScreen.forTrip({super.key})
    : dayIndex = 0,
      returnSelection = true;

  @override
  State<AddExpenseCategoryScreen> createState() =>
      _AddExpenseCategoryScreenState();
}

class _AddExpenseCategoryScreenState extends State<AddExpenseCategoryScreen> {
  ExpenseCategory _selectedCategory = ExpenseCategory.accommodation;

  void _continueToDetails() {
    if (widget.returnSelection) {
      Navigator.of(context).pop(_selectedCategory);
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ExpenseFormScreen(
          dayIndex: widget.dayIndex,
          category: _selectedCategory,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.white,
      appBar: const ExpenseTopBar(title: 'Add Expense'),
      body: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 24, 16, 36),
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 8,
                  ),
                  children: [
                    Text(
                      'Which category does this expense belong to?',
                      style: AppTypography.h3.copyWith(
                        color: AppColors.secondaryDark,
                        fontWeight: FontWeight.w800,
                        fontSize: 18,
                        height: 1.15,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 42),
                    Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 420),
                        child: GridView(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          clipBehavior: Clip.none,
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 3,
                                mainAxisSpacing: 20,
                                crossAxisSpacing: 18,
                                mainAxisExtent: 100,
                              ),
                          children: [
                            for (final category in ExpenseCategory.values)
                              _CategoryTile(
                                category: category,
                                isSelected: _selectedCategory == category,
                                onTap: () => setState(
                                  () => _selectedCategory = category,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              AppButton(
                text: 'Continue',
                variant: AppButtonVariant.primaryNavy,
                borderRadius: 16,
                iconTrailing: const Icon(
                  Iconsax.arrow_right_1,
                  color: AppColors.white,
                  size: 20,
                ),
                onPressed: _continueToDetails,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CategoryTile extends StatelessWidget {
  final ExpenseCategory category;
  final bool isSelected;
  final VoidCallback onTap;

  const _CategoryTile({
    required this.category,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final bg = isSelected ? AppColors.primaryOrange : AppColors.white;
    final fg = isSelected ? AppColors.white : AppColors.secondaryDark;

    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
        decoration: BoxDecoration(
          color: bg,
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
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AppIcon(category.icon, color: fg, size: 44),
            const SizedBox(height: 10),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                category.label,
                style: AppTypography.caption.copyWith(
                  color: fg,
                  fontWeight: FontWeight.w700,
                  fontSize: 12.5,
                ),
                maxLines: 1,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
