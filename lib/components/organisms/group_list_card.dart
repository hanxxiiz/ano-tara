import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_typography.dart';
import '../../models/group_models.dart';
import '../atoms/app_avatar.dart';
import '../atoms/app_tap_bounce.dart';

/// One group in the Groups list (05.01).
/// Recipe: group photo (or initial), name, member tokens, and next-trip pill.
class GroupListCard extends StatelessWidget {
  final GroupSummary group;
  final VoidCallback onTap;

  const GroupListCard({super.key, required this.group, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final latest = group.latestTripTitle;
    final next = group.nextTripTitle;

    return AppTapBounce(
      semanticLabel: group.name,
      onTap: onTap,
      builder: (context, pressed) => ExcludeSemantics(
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: AppColors.white,
            borderRadius: BorderRadius.circular(15),
            border: Border.all(color: AppColors.secondaryDark, width: 2),
          ),
          child: Row(
            children: [
              GroupPhotoSquare(
                name: group.name,
                photoUrl: group.avatarUrl ?? group.photoUrl,
                width: 105,
                height: 100,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      group.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.h4.copyWith(
                        color: AppColors.secondaryDark,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 8),
                    AppAvatarGroup(
                      names: group.memberNames,
                      imageUrls: group.memberAvatarUrls,
                      maxVisible: 4,
                      avatarSize: 20,
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.nextTripPill,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        latest != null
                            ? 'Latest: $latest'
                            : next != null
                            ? 'Next: $next'
                            : 'No trips yet',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.bodySmall.copyWith(
                          color: AppColors.primaryNavy,
                          fontWeight: FontWeight.w700,
                          fontSize: 11,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Group photo, or the capitalized first letter of the group name on the
/// orange tile when there is no photo.
class GroupPhotoSquare extends StatelessWidget {
  const GroupPhotoSquare({
    super.key,
    required this.name,
    this.photoUrl,
    this.width = 90,
    this.height = 90,
    this.radius = 10,
  });

  final String name;
  final String? photoUrl;
  final double width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final trimmed = name.trim();
    final initial = trimmed.isEmpty
        ? ''
        : trimmed.characters.first.toUpperCase();
    final url = photoUrl;
    final innerRadius = radius > 2 ? radius - 2 : 0.0;
    final letter = Center(
      child: Text(
        initial,
        style: TextStyle(
          fontFamily: 'Urbanist',
          color: AppColors.white,
          fontWeight: FontWeight.w800,
          fontSize: height * 0.46,
          height: 1,
        ),
      ),
    );

    return Container(
      width: width,
      height: height,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppColors.primaryOrange,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: AppColors.secondaryDark, width: 2),
      ),
      child: url == null || url.isEmpty
          ? letter
          : ClipRRect(
              borderRadius: BorderRadius.circular(innerRadius),
              child: Image.network(
                url,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => letter,
              ),
            ),
    );
  }
}
