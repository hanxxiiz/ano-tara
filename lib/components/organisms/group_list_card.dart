import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_typography.dart';
import '../../models/group_models.dart';
import '../atoms/app_avatar.dart';
import '../atoms/app_tap_bounce.dart';

/// One group in the Groups list (05.01).
/// Recipe: photo square (or the group's initial) + name / organizer
/// + member tokens + "Next: trip" pill.
class GroupListCard extends StatelessWidget {
  final GroupSummary group;
  final VoidCallback onTap;

  const GroupListCard({super.key, required this.group, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final extra = group.memberNames.length - 4;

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
            boxShadow: [
              BoxShadow(
                color: AppColors.secondaryDark,
                offset: Offset(0, pressed ? 2 : 4),
                blurRadius: 0,
              ),
            ],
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
                    if (group.organizerName.isNotEmpty)
                      Text(
                        group.organizerName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.bodySmall.copyWith(
                          color: AppColors.carla,
                        ),
                      ),
                    const SizedBox(height: 8),
                    AppMemberTokenCluster(
                      size: 20,
                      extraCount: extra > 0 ? extra : 0,
                    ),
                    if (group.nextTripTitle != null) ...[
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
                          'Next: ${group.nextTripTitle}',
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
          : Image.network(
              url,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => letter,
            ),
    );
  }
}
