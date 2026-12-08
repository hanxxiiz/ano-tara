import 'package:flutter/material.dart';

import 'atoms/app_filter_button.dart';

/// Filter pill on the Notifications tabs. Same as [AppFilterButton]; kept so
/// existing call sites and test keys keep working.
class InvitationFilter extends StatelessWidget {
  const InvitationFilter({
    super.key,
    required this.onTap,
    this.label = 'Filter',
    this.hasActiveFilters = false,
  });

  final VoidCallback onTap;
  final String label;
  final bool hasActiveFilters;

  @override
  Widget build(BuildContext context) => AppFilterButton(
    onTap: onTap,
    label: label,
    hasActiveFilters: hasActiveFilters,
  );
}
