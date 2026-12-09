import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../components/atoms/app_icon.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_typography.dart';
import '../../data/place_service.dart';

class PlaceSearchBar extends StatelessWidget {
  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;
  final VoidCallback? onTap;
  final Key fieldKey;

  const PlaceSearchBar({
    super.key,
    required this.controller,
    required this.hint,
    required this.onChanged,
    required this.onClear,
    this.onTap,
    this.fieldKey = const ValueKey('destination-search'),
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 52,
      decoration: BoxDecoration(
        color: AppColors.secondaryLight,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.secondaryDark, width: 2),
        boxShadow: const [
          BoxShadow(
            color: AppColors.secondaryDark,
            offset: Offset(0, 4),
            blurRadius: 0,
          ),
        ],
      ),
      child: Row(
        children: [
          const SizedBox(width: 14),
          const Icon(
            Iconsax.search_normal_1,
            size: 20,
            color: AppColors.secondaryDark,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              key: fieldKey,
              controller: controller,
              onChanged: onChanged,
              onTap: onTap,
              textInputAction: TextInputAction.search,
              style: AppTypography.bodyMedium.copyWith(
                color: AppColors.secondaryDark,
              ),
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                hintText: hint,
                hintStyle: AppTypography.bodyMedium.copyWith(
                  color: AppColors.shayne,
                ),
              ),
            ),
          ),
          if (controller.text.isNotEmpty)
            IconButton(
              tooltip: 'Clear search',
              onPressed: onClear,
              icon: const Icon(
                Icons.close_rounded,
                size: 18,
                color: AppColors.secondaryDark,
              ),
            ),
        ],
      ),
    );
  }
}

class PlaceSearchResults extends StatelessWidget {
  final List<PlaceResult> results;
  final String typed;
  final String noun;
  final ValueChanged<PlaceResult> onSelect;

  const PlaceSearchResults({
    super.key,
    required this.results,
    required this.typed,
    required this.noun,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final places = uniquePlaces(results).take(5).toList();
    final query = typed.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    final rows = <Widget>[
      for (final place in places)
        _ResultRow(
          icon: Iconsax.location5,
          title: place.name,
          subtitle: place.address,
          onTap: () => onSelect(place),
        ),
      if (query.isNotEmpty &&
          !places.any(
            (place) =>
                place.name.trim().toLowerCase().replaceAll(
                  RegExp(r'\s+'),
                  ' ',
                ) ==
                query,
          ))
        _ResultRow(
          icon: Iconsax.edit_25,
          title: 'Use "$typed"',
          subtitle: 'Set as a custom $noun',
          onTap: () => onSelect(PlaceResult.custom(typed)),
        ),
    ];

    return Container(
      constraints: const BoxConstraints(maxHeight: 280),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.secondaryDark, width: 2),
      ),
      child: ListView.separated(
        shrinkWrap: true,
        padding: EdgeInsets.zero,
        itemCount: rows.length,
        separatorBuilder: (_, _) =>
            const Divider(height: 1, color: AppColors.borderLight),
        itemBuilder: (_, i) => rows[i],
      ),
    );
  }
}

class _ResultRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _ResultRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          children: [
            AppIcon(icon, size: 18, color: AppColors.primaryOrange),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.titleMedium.copyWith(
                      color: AppColors.secondaryDark,
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                    ),
                  ),
                  if (subtitle.isNotEmpty)
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.caption.copyWith(
                        color: AppColors.slate,
                        fontSize: 11,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
