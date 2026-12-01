import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';
import '../atoms/app_button.dart';
import 'app_bottom_sheet.dart';
import 'app_radio_option.dart';

/// Shared layout for the filter sheets: a radio section for the filter,
/// a radio section for the sort order, and Reset / Apply Filters actions.
/// Pops with the selected `(filter, sort)` pair on apply.
class AppFilterSortSheet<F, S> extends StatefulWidget {
  final String title;
  final String? filterTitle;
  final List<F> filterOptions;
  final String Function(F) filterLabel;
  final F initialFilter;
  final F defaultFilter;
  final List<S> sortOptions;
  final String Function(S) sortLabel;
  final S initialSort;
  final S defaultSort;
  final String applyLabel;

  const AppFilterSortSheet({
    super.key,
    required this.title,
    required this.filterTitle,
    required this.filterOptions,
    required this.filterLabel,
    required this.initialFilter,
    required this.defaultFilter,
    required this.sortOptions,
    required this.sortLabel,
    required this.initialSort,
    required this.defaultSort,
    this.applyLabel = 'Apply Filters',
  });

  @override
  State<AppFilterSortSheet<F, S>> createState() =>
      _AppFilterSortSheetState<F, S>();
}

class _AppFilterSortSheetState<F, S> extends State<AppFilterSortSheet<F, S>> {
  late F _filter = widget.initialFilter;
  late S _sort = widget.initialSort;

  @override
  Widget build(BuildContext context) {
    return AppBottomSheet(
      title: widget.title,
      showTitleMarker: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(top: 14, bottom: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (widget.filterTitle != null) ...[
                    AppSheetSectionTitle(widget.filterTitle!),
                    const SizedBox(height: 10),
                    for (final option in widget.filterOptions)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: AppRadioOption(
                          label: widget.filterLabel(option),
                          isSelected: _filter == option,
                          onTap: () => setState(() => _filter = option),
                        ),
                      ),
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 14),
                      child: Divider(
                        height: 1,
                        thickness: 1,
                        color: AppColors.ann,
                      ),
                    ),
                    const AppSheetSectionTitle('Sort By'),
                    const SizedBox(height: 10),
                  ],
                  for (final sort in widget.sortOptions)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: AppRadioOption(
                        label: widget.sortLabel(sort),
                        isSelected: _sort == sort,
                        onTap: () => setState(() => _sort = sort),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 14),
            child: Divider(height: 1, thickness: 1, color: AppColors.ann),
          ),
          Row(
            children: [
              Expanded(
                child: AppButton(
                  text: 'Reset',
                  variant: AppButtonVariant.secondary,
                  borderRadius: 16,
                  customHeight: 50,
                  onPressed: () => setState(() {
                    _filter = widget.defaultFilter;
                    _sort = widget.defaultSort;
                  }),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: AppButton(
                  text: widget.applyLabel,
                  borderRadius: 16,
                  customHeight: 50,
                  onPressed: () => Navigator.of(context).pop((_filter, _sort)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
