import 'package:flutter/material.dart';

import '../../../../components/molecules/app_toast.dart';
import '../../../../components/organisms/app_top_bar.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_typography.dart';
import '../../../../core/theme/slide_page_route.dart';
import '../../../../models/member_preferences.dart';
import '../../../../screens/onboarding/onboarding_steps.dart';
import '../../data/profile_repository.dart';
import '../widgets/preference_category.dart';
import 'preference_screens.dart';

String budgetPreferenceLabel(MemberPreferences preferences) {
  if (!preferences.hasBudget) return 'Not set';

  final min = preferences.budgetMin;
  final max = preferences.budgetMax;
  return min == max ? _peso(min) : '${_peso(min)} – ${_peso(max)}';
}

String _peso(num amount) {
  final parts = amount.toString().split('.');
  final whole = parts.first.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => ',',
  );
  final fraction = parts.length > 1 && parts.last != '0'
      ? '.${parts.last}'
      : '';
  return '\u20b1$whole$fraction';
}

class BudgetPreferenceScreen extends StatelessWidget {
  const BudgetPreferenceScreen({super.key, required this.repository});

  final ProfileRepository repository;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.white,
      appBar: AppTopBar(
        title: 'Budget Preference',
        actions: [
          PreferenceEditPill(
            onTap: () => Navigator.of(context).push(
              InstantPageRoute<bool>(
                builder: (_) =>
                    _BudgetPreferenceEditScreen(repository: repository),
              ),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: preferencePagePadding,
        children: [
          ValueListenableBuilder<MemberPreferences>(
            valueListenable: repository.preferences,
            builder: (context, preferences, _) {
              if (!preferences.hasBudget) {
                return Text(
                  budgetPreferenceLabel(preferences),
                  style: AppTypography.titleLarge,
                  textAlign: TextAlign.center,
                );
              }
              return ExcludeFocus(
                child: IgnorePointer(
                  child: BudgetStep(
                    minimum: preferences.budgetMin,
                    maximum: preferences.budgetMax,
                    onChanged: (_, _) {},
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _BudgetPreferenceEditScreen extends StatefulWidget {
  const _BudgetPreferenceEditScreen({required this.repository});

  final ProfileRepository repository;

  @override
  State<_BudgetPreferenceEditScreen> createState() =>
      _BudgetPreferenceEditScreenState();
}

class _BudgetPreferenceEditScreenState
    extends State<_BudgetPreferenceEditScreen> {
  (num, num)? _draft;
  bool _saving = false;

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    final current = widget.repository.preferences.value;
    final (minimum, maximum) =
        _draft ??
        (current.hasBudget
            ? (current.budgetMin, current.budgetMax)
            : (2000, 10000));
    try {
      await widget.repository.save(
        current.copyWith(budgetMin: minimum, budgetMax: maximum),
      );
      if (!mounted) return;
      setState(() => _saving = false);
      showAppToast(context, 'Budget Preference updated.');
      Navigator.of(context).pop(true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      showAppToast(
        context,
        "Couldn't save your budget. Please try again.",
        type: AppToastType.error,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final saved = widget.repository.preferences.value;
    final (minimum, maximum) =
        _draft ??
        (saved.hasBudget
            ? onboardingBudgetRange(saved.budgetMin, saved.budgetMax)
            : (2000, 10000));
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        backgroundColor: AppColors.white,
        appBar: AppTopBar(title: 'Edit Budget Preference'),
        body: PreferenceEditBody(
          saving: _saving,
          onSave: _save,
          content: ListView(
            padding: preferencePagePadding,
            children: [
              BudgetStep(
                minimum: minimum,
                maximum: maximum,
                onChanged: (min, max) {
                  if (!_saving) setState(() => _draft = (min, max));
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
