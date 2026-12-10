import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_typography.dart';

class TripGroupPill extends StatelessWidget {
  final String groupName;

  const TripGroupPill({super.key, required this.groupName});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFF8CA7C5),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        groupName.trim(),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: AppTypography.titleMedium.copyWith(
          color: AppColors.white,
          fontSize: 10,
        ),
      ),
    );
  }
}
