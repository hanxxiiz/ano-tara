import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/app_typography.dart';
import '../atoms/app_avatar.dart';
import '../atoms/app_button.dart';

/// O02 Group header organism matching Figma "05.03 Group details":
/// Recipe: Yellow band with the role badge in its top-right corner, a large
/// group avatar overlapping the band, the name and member tokens beside it,
/// then the Plan a Trip CTA + organizer-only actions menu.
class GroupHeaderOrganism extends StatelessWidget {
  final String groupName;
  final String description;
  final String aboutLabel;
  final String? avatarUrl;
  final bool isOrganizer;
  final List<String> memberNames;
  final VoidCallback? onPlanTripTap;

  /// Opens Group Actions. Only rendered for organizers.
  final VoidCallback? onMenuTap;

  /// Name whose first letter fills the avatar when there is no photo.
  /// Defaults to [groupName].
  final String? avatarName;
  final String? photoUrl;

  const GroupHeaderOrganism({
    super.key,
    required this.groupName,
    this.description = '',
    this.aboutLabel = 'ABOUT THIS GROUP',
    this.avatarUrl,
    this.isOrganizer = false,
    this.memberNames = const [],
    this.onPlanTripTap,
    this.onMenuTap,
    this.avatarName,
    this.photoUrl,
  });

  static const double _bandHeight = 48;
  static const double _avatarSize = 88;
  static const double _sidePadding = 21;
  static const double _buttonHeight = 40;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: AppColors.secondaryDark, width: 2),
        boxShadow: const [
          BoxShadow(
            color: AppColors.secondaryDark,
            offset: Offset(0, 4),
            blurRadius: 0,
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                height: _bandHeight,
                decoration: const BoxDecoration(
                  color: AppColors.semanticYellow,
                  border: Border(
                    bottom: BorderSide(
                      color: AppColors.secondaryDark,
                      width: 2,
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  _sidePadding + _avatarSize + 16,
                  12,
                  14,
                  0,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      groupName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.h2.copyWith(
                        fontWeight: FontWeight.w800,
                        color: AppColors.secondaryDark,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 6),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: AppInitialsTokenRow(
                        names: memberNames,
                        maxVisible: 4,
                        size: 26,
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  _sidePadding,
                  16,
                  _sidePadding,
                  0,
                ),
                child: Container(
                  width: double.infinity,
                  constraints: const BoxConstraints(minHeight: 140),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: AppColors.secondaryDark,
                      width: 1.8,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        aboutLabel,
                        style: AppTypography.caption.copyWith(
                          color: AppColors.shayne,
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.6,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        description.trim().isEmpty
                            ? 'No description provided.'
                            : description,
                        style: AppTypography.bodyLarge.copyWith(
                          color: AppColors.secondaryDark,
                          fontSize: 16,
                          height: 1.2,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  _sidePadding,
                  20,
                  _sidePadding,
                  22,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: AppButton(
                        text: 'Plan a Trip',
                        variant: AppButtonVariant.secondary,
                        size: AppButtonSize.small,
                        customHeight: _buttonHeight,
                        borderRadius: 12,
                        iconLeading: const Icon(
                          Icons.add_rounded,
                          size: 20,
                          color: AppColors.secondaryDark,
                        ),
                        onPressed: onPlanTripTap ?? () {},
                      ),
                    ),
                    if (isOrganizer) ...[
                      const SizedBox(width: 12),
                      _MenuButton(onTap: onMenuTap),
                    ],
                  ],
                ),
              ),
            ],
          ),
          Positioned(
            top: 10,
            right: 12,
            child: _RoleBadge(isOrganizer: isOrganizer),
          ),
          Positioned(
            left: _sidePadding,
            top: _bandHeight - 20,
            child: _GroupAvatar(
              name: avatarName ?? groupName,
              photoUrl: avatarUrl ?? photoUrl,
              size: _avatarSize,
            ),
          ),
        ],
      ),
    );
  }
}

class _RoleBadge extends StatelessWidget {
  final bool isOrganizer;

  const _RoleBadge({required this.isOrganizer});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 24,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: isOrganizer ? AppColors.primaryOrange : AppColors.primaryNavy,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        isOrganizer ? 'Organizer' : 'Member',
        style: AppTypography.badge.copyWith(
          color: AppColors.white,
          fontSize: 12,
          fontWeight: FontWeight.w700,
          letterSpacing: 0,
        ),
      ),
    );
  }
}

/// Same size, color and press animation as the "Plan a Trip" button.
class _MenuButton extends StatelessWidget {
  final VoidCallback? onTap;

  const _MenuButton({this.onTap});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Group actions',
      excludeSemantics: true,
      onTap: onTap,
      child: AppButton(
        variant: AppButtonVariant.secondary,
        size: AppButtonSize.small,
        customHeight: GroupHeaderOrganism._buttonHeight,
        borderRadius: 12,
        width: 48,
        isFullWidth: false,
        iconLeading: const Icon(
          Iconsax.more,
          size: 20,
          color: AppColors.secondaryDark,
        ),
        onPressed: onTap ?? () {},
      ),
    );
  }
}

/// Round group avatar: the photo when there is one, otherwise the group
/// name's capitalized first letter.
class _GroupAvatar extends StatelessWidget {
  const _GroupAvatar({required this.name, required this.size, this.photoUrl});

  final String name;
  final String? photoUrl;
  final double size;

  @override
  Widget build(BuildContext context) {
    final trimmed = name.trim();
    final initial = trimmed.isEmpty
        ? ''
        : trimmed.characters.first.toUpperCase();
    final letter = Center(
      child: Text(
        initial,
        style: TextStyle(
          fontFamily: 'Urbanist',
          color: AppColors.white,
          fontWeight: FontWeight.w800,
          fontSize: size * 0.44,
          height: 1,
        ),
      ),
    );
    final url = photoUrl;
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: const BoxDecoration(
        color: AppColors.primaryOrange,
        shape: BoxShape.circle,
        border: Border.fromBorderSide(
          BorderSide(color: AppColors.secondaryDark, width: 2),
        ),
        boxShadow: [
          BoxShadow(color: AppColors.secondaryDark, offset: Offset(0, 3)),
        ],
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
