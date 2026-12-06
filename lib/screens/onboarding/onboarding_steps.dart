import 'package:flutter/material.dart';

import '../../models/member_preferences.dart';
import '../../theme/app_theme.dart';
import '../../widgets/onboarding_widgets.dart';

const othersLabel = 'Others';

const activityOptions = [
  ChoiceOption('Beaches', Icons.beach_access_rounded),
  ChoiceOption('Food Trips', Icons.restaurant_rounded),
  ChoiceOption('Sightseeing', Icons.visibility_rounded),
  ChoiceOption('Hiking', Icons.terrain_rounded),
  ChoiceOption('Museums', Icons.museum_rounded),
  ChoiceOption('Shopping', Icons.shopping_bag_rounded),
  ChoiceOption('Nightlife', Icons.nightlife_rounded),
  ChoiceOption('Nature Trips', Icons.park_rounded),
  ChoiceOption(othersLabel, Icons.add_circle_rounded),
];

const dietaryOptions = [
  ChoiceOption('Gluten-free', Icons.grass_rounded),
  ChoiceOption('Vegetarian', Icons.eco_rounded),
  ChoiceOption('Pescatarian', Icons.set_meal_rounded),
  ChoiceOption('Keto', Icons.egg_alt_rounded),
  ChoiceOption('Vegan', Icons.spa_rounded),
  ChoiceOption(othersLabel, Icons.add_circle_rounded),
];

const allergyOptions = [
  ChoiceOption('Seafood', Icons.set_meal_rounded),
  ChoiceOption('Peanuts', Icons.grain_rounded),
  ChoiceOption('Dairy', Icons.local_drink_rounded),
  ChoiceOption('Gluten', Icons.bakery_dining_rounded),
  ChoiceOption('Eggs', Icons.egg_rounded),
  ChoiceOption('Shellfish', Icons.water_rounded),
  ChoiceOption('Soy', Icons.eco_rounded),
  ChoiceOption('Sesame', Icons.scatter_plot_rounded),
  ChoiceOption(othersLabel, Icons.add_circle_rounded),
];

/// Budget stops shown under the slider. The last one means "10,000+".
const budgetStops = [500, 1000, 2000, 5000, 10000];

const weekDays = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

/// Selected tile color per step, as in the Figma screens.
const _activitySelected = AppColors.ink;
const _dietarySelected = AppColors.navy;
const _allergySelected = AppColors.accent;

/// Horizontal inset of the budget slider track; the tick labels use it too.
const _sliderOverlayRadius = 21.0;

/// Lighter orange used for unselected day chips.
const _dayIdle = Color(0xFFF0A492);

String formatPeso(int amount) {
  final digits = amount.toString().replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => ',',
  );
  return amount >= budgetStops.last ? '₱$digits+' : '₱$digits';
}

/// Multi-select tile grid, with a "Please specify..." box when Others is on.
class ChoiceStep extends StatelessWidget {
  const ChoiceStep({
    super.key,
    required this.title,
    required this.options,
    required this.selected,
    required this.onToggle,
    required this.otherController,
    required this.selectedColor,
  });

  final String title;
  final List<ChoiceOption> options;
  final Set<String> selected;
  final ValueChanged<String> onToggle;
  final TextEditingController otherController;
  final Color selectedColor;

  factory ChoiceStep.activities({
    required Set<String> selected,
    required ValueChanged<String> onToggle,
    required TextEditingController otherController,
  }) => ChoiceStep(
    title: 'What kind of activities do you enjoy\nmost when traveling?',
    options: activityOptions,
    selected: selected,
    onToggle: onToggle,
    otherController: otherController,
    selectedColor: _activitySelected,
  );

  factory ChoiceStep.dietary({
    required Set<String> selected,
    required ValueChanged<String> onToggle,
    required TextEditingController otherController,
  }) => ChoiceStep(
    title: 'Do you have any dietary preferences?',
    options: dietaryOptions,
    selected: selected,
    onToggle: onToggle,
    otherController: otherController,
    selectedColor: _dietarySelected,
  );

  factory ChoiceStep.allergies({
    required Set<String> selected,
    required ValueChanged<String> onToggle,
    required TextEditingController otherController,
  }) => ChoiceStep(
    title: 'Do you have any food allergies\nor restrictions?',
    options: allergyOptions,
    selected: selected,
    onToggle: onToggle,
    otherController: otherController,
    selectedColor: _allergySelected,
  );

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        QuestionHeader(title: title, subtitle: 'Select all that apply.'),
        const SizedBox(height: 30),
        ChoiceGrid(
          options: options,
          selected: selected,
          onToggle: onToggle,
          selectedColor: selectedColor,
        ),
        if (selected.contains(othersLabel)) ...[
          const SizedBox(height: 18),
          NotesField(controller: otherController, hint: 'Please specify...'),
        ],
      ],
    );
  }
}

// Stops for the onboarding range shown in the design.
const onboardingBudgetStops = [500, 2000, 5000, 10000, 50000, 100000];

String _rangeAmount(num amount) {
  final parts = amount.toString().split('.');
  final digits = parts.first.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => ',',
  );
  final decimals = parts.length > 1 && int.parse(parts[1]) != 0
      ? '.${parts[1]}'
      : '';
  return '\u20b1$digits$decimals';
}

int _nearestBudgetIndex(num amount) {
  var closest = 0;
  for (var i = 1; i < onboardingBudgetStops.length; i++) {
    if ((onboardingBudgetStops[i] - amount).abs() <
        (onboardingBudgetStops[closest] - amount).abs()) {
      closest = i;
    }
  }
  return closest;
}

/// Show older single-value or very narrow budgets as adjacent slider stops.
(num, num) onboardingBudgetRange(num minimum, num maximum) {
  final minIndex = _nearestBudgetIndex(minimum);
  final maxIndex = _nearestBudgetIndex(maximum);
  if (minIndex < maxIndex) return (minimum, maximum);
  if (maxIndex > 0) {
    return (
      onboardingBudgetStops[maxIndex - 1],
      onboardingBudgetStops[maxIndex],
    );
  }
  return (onboardingBudgetStops[0], onboardingBudgetStops[1]);
}

class BudgetStep extends StatelessWidget {
  const BudgetStep({
    super.key,
    required this.minimum,
    required this.maximum,
    required this.onChanged,
  });

  final num minimum;
  final num maximum;
  final void Function(num minimum, num maximum) onChanged;

  @override
  Widget build(BuildContext context) {
    final minIndex = _nearestBudgetIndex(minimum);
    final maxIndex = _nearestBudgetIndex(maximum);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          "What\u2019s your usual budget\nfor a trip or hangout?",
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            color: AppColors.ink,
            height: 1.2,
          ),
        ),
        const SizedBox(height: 12),
        const Text(
          'Set your preferred budget.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: AppColors.ink,
          ),
        ),
        const SizedBox(height: 36),
        Container(
          height: 100,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.navy,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: AppColors.ink, width: 2),
            boxShadow: const [
              BoxShadow(color: AppColors.ink, offset: Offset(0, 8)),
            ],
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Row(
                children: [
                  Expanded(
                    child: _BudgetValue(
                      label: 'MIN',
                      amount: minimum,
                      color: const Color(0xFFC5D1E1),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _BudgetValue(
                      label: 'MAX',
                      amount: maximum,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
              Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                  color: AppColors.ink,
                  shape: BoxShape.circle,
                ),
                child: const Text(
                  '\u2013',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 19,
                    height: 1,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 34),
        Stack(
          alignment: Alignment.center,
          children: [
            Container(
              height: 30,
              decoration: BoxDecoration(
                color: const Color(0xFFE7E5E2),
                borderRadius: BorderRadius.circular(15),
              ),
            ),
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 30,
                activeTrackColor: AppColors.ink,
                inactiveTrackColor: Colors.transparent,
                activeTickMarkColor: Colors.transparent,
                inactiveTickMarkColor: Colors.transparent,
                rangeThumbShape: const _BudgetThumb(),
                thumbColor: AppColors.ink,
                overlayColor: AppColors.ink.withValues(alpha: 0.12),
                rangeTrackShape: const RectangularRangeSliderTrackShape(),
                showValueIndicator: ShowValueIndicator.never,
                padding: EdgeInsets.zero,
              ),
              child: RangeSlider(
                key: const ValueKey('onboarding-budget-range'),
                values: RangeValues(minIndex.toDouble(), maxIndex.toDouble()),
                min: 0,
                max: (onboardingBudgetStops.length - 1).toDouble(),
                divisions: onboardingBudgetStops.length - 1,
                semanticFormatterCallback: (v) =>
                    _rangeAmount(onboardingBudgetStops[v.round()]),
                onChanged: (values) {
                  if (values.start.round() >= values.end.round()) return;
                  final min = values.start.round() == minIndex
                      ? minimum
                      : onboardingBudgetStops[values.start.round()];
                  final max = values.end.round() == maxIndex
                      ? maximum
                      : onboardingBudgetStops[values.end.round()];
                  if (min < max) {
                    onChanged(min, max);
                  }
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        LayoutBuilder(
          builder: (context, constraints) {
            const inset = _sliderOverlayRadius;
            const labelWidth = 58.0;
            final step =
                (constraints.maxWidth - inset * 2) /
                (onboardingBudgetStops.length - 1);
            return SizedBox(
              height: 44,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  for (var i = 0; i < onboardingBudgetStops.length; i++)
                    Positioned(
                      left: inset + step * i - labelWidth / 2,
                      width: labelWidth,
                      child: Column(
                        children: [
                          Container(width: 3, height: 14, color: AppColors.ink),
                          const SizedBox(height: 8),
                          FittedBox(
                            child: Text(
                              '${_rangeAmount(onboardingBudgetStops[i]).substring(1)}${i == onboardingBudgetStops.length - 1 ? '+' : ''}',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w900,
                                color: AppColors.ink,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}

class _BudgetValue extends StatelessWidget {
  const _BudgetValue({
    required this.label,
    required this.amount,
    required this.color,
  });
  final String label;
  final num amount;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: AppColors.ink, width: 2),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 11,
            letterSpacing: 2,
            fontWeight: FontWeight.w800,
            color: AppColors.ink,
          ),
        ),
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              _rangeAmount(amount),
              key: ValueKey('onboarding-budget-$label'),
              style: const TextStyle(
                fontSize: 25,
                fontWeight: FontWeight.w900,
                color: AppColors.ink,
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

class _BudgetThumb extends RangeSliderThumbShape {
  const _BudgetThumb();
  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) =>
      const Size.fromRadius(21);
  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    bool isDiscrete = false,
    bool isEnabled = false,
    bool? isOnTop,
    required SliderThemeData sliderTheme,
    TextDirection? textDirection,
    Thumb? thumb,
    bool? isPressed,
  }) {
    context.canvas.drawCircle(center, 21, Paint()..color = Colors.white);
    context.canvas.drawCircle(center, 17.5, Paint()..color = AppColors.ink);
  }
}

class PaceStep extends StatelessWidget {
  const PaceStep({super.key, required this.pace, required this.onChanged});

  final TravelPace? pace;
  final ValueChanged<TravelPace> onChanged;

  static const _cards = [
    (
      TravelPace.relaxed,
      'Relaxed',
      'Slow mornings, spontaneous plans, and plenty of time to unwind.',
      Icons.air_rounded,
    ),
    (
      TravelPace.balanced,
      'Balanced',
      'A healthy mix of activities and downtime to recharge.',
      Icons.hourglass_bottom_rounded,
    ),
    (
      TravelPace.packed,
      'Packed',
      'Make the most of every moment with a full itinerary.',
      Icons.timer_rounded,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const QuestionHeader(
          title: 'How do you usually like to travel?',
          subtitle: 'Choose the pace that suits you best.',
        ),
        const SizedBox(height: 30),
        for (final (value, title, description, icon) in _cards) ...[
          _PaceCard(
            title: title,
            description: description,
            icon: icon,
            isSelected: pace == value,
            onTap: () => onChanged(value),
          ),
          const SizedBox(height: 16),
        ],
      ],
    );
  }
}

class _PaceCard extends StatelessWidget {
  const _PaceCard({
    required this.title,
    required this.description,
    required this.icon,
    required this.isSelected,
    required this.onTap,
  });

  final String title;
  final String description;
  final IconData icon;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(15);
    final foreground = isSelected ? Colors.white : AppColors.ink;

    return Semantics(
      selected: isSelected,
      button: true,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: const [
            BoxShadow(color: AppColors.ink, offset: Offset(0, 4)),
          ],
        ),
        child: Material(
          color: isSelected ? AppColors.navy : Colors.white,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: radius,
            side: const BorderSide(color: AppColors.ink, width: 2),
          ),
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(11),
              child: Row(
                children: [
                  Container(
                    width: 72,
                    height: 72,
                    decoration: BoxDecoration(
                      color: AppColors.accent,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(icon, color: Colors.white, size: 32),
                  ),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: foreground,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          description,
                          style: TextStyle(
                            fontSize: 12,
                            color: foreground,
                            height: 1.3,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, color: foreground),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class DaysStep extends StatelessWidget {
  const DaysStep({super.key, required this.selected, required this.onToggle});

  final Set<String> selected;
  final ValueChanged<String> onToggle;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const QuestionHeader(
          title: 'When are you usually available\nfor travel?',
          subtitle: 'Select the days that generally work for you.',
        ),
        const SizedBox(height: 30),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 22,
          runSpacing: 20,
          children: [
            for (final day in weekDays)
              _DayChip(
                label: day,
                isSelected: selected.contains(day),
                onTap: () => onToggle(day),
              ),
          ],
        ),
      ],
    );
  }
}

class _DayChip extends StatelessWidget {
  const _DayChip({
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(16);
    return Semantics(
      selected: isSelected,
      button: true,
      child: Container(
        width: 137,
        height: 50,
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: const [
            BoxShadow(color: AppColors.ink, offset: Offset(0, 4)),
          ],
        ),
        child: Material(
          color: isSelected ? AppColors.accent : _dayIdle,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: radius,
            side: const BorderSide(color: AppColors.ink, width: 2),
          ),
          child: InkWell(
            onTap: onTap,
            child: Center(
              child: Text(
                label,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class NotesStep extends StatelessWidget {
  const NotesStep({super.key, required this.controller});

  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const QuestionHeader(
          title: 'Anything else we should keep in mind?',
          subtitle: 'Optional notes to further customize your suggestions.',
        ),
        const SizedBox(height: 40),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 15),
          child: NotesField(
            controller: controller,
            minLines: 16,
            hint: 'I prefer morning activities, avoid long travel times...',
          ),
        ),
      ],
    );
  }
}
