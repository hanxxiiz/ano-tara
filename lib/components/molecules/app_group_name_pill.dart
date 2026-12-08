import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_typography.dart';

class AppGroupNamePill extends StatelessWidget {
  const AppGroupNamePill({super.key, required this.groupName});

  final String groupName;

  @override
  Widget build(BuildContext context) {
    final name = groupName.trim();
    if (name.isEmpty) return const SizedBox.shrink();

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
      decoration: BoxDecoration(
        color: AppColors.semanticYellow,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.secondaryDark, width: 1.5),
      ),
      child: Text(
        name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: AppTypography.badge.copyWith(
          color: AppColors.secondaryDark,
          fontSize: 10,
          letterSpacing: 0,
        ),
      ),
    );
  }
}
