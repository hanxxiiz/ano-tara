import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';
import '../../core/constants/app_colors.dart';
import 'app_icon.dart';

enum AppAvatarType { singleUser, group, initials }

/// Avatar atom matching Figma "Avatars" board:
/// Supports single user avatar (yellow circle), group avatar (orange with group icon), and avatar cluster.
/// When [imageUrl] is set, the picture is shown
/// inside the circle; the icon is the fallback while it loads or if it fails.
class AppAvatar extends StatelessWidget {
  final String? name;
  final String? imageUrl;
  final double size;
  final AppAvatarType type;
  final Color? backgroundColor;
  final Color? textColor;
  final bool hasBorder;
  final bool showShadow;
  final double borderWidth;

  const AppAvatar({
    super.key,
    this.name,
    this.imageUrl,
    this.size = 44.0,
    this.type = AppAvatarType.singleUser,
    this.backgroundColor,
    this.textColor,
    this.hasBorder = false,
    this.showShadow = true,
    this.borderWidth = 2.0,
  });

  factory AppAvatar.group({double size = 56.0, String? imageUrl}) {
    return AppAvatar(
      size: size,
      imageUrl: imageUrl,
      type: AppAvatarType.group,
      hasBorder: true,
      backgroundColor: AppColors.primaryOrange,
    );
  }

  factory AppAvatar.singleUser({double size = 44.0, String? imageUrl}) {
    return AppAvatar(
      size: size,
      imageUrl: imageUrl,
      type: AppAvatarType.singleUser,
      backgroundColor: AppColors.semanticYellow,
    );
  }

  @override
  Widget build(BuildContext context) {
    final Color bg =
        backgroundColor ??
        (type == AppAvatarType.group
            ? AppColors.primaryOrange
            : AppColors.semanticYellow);
    final hasOffsetShadow = hasBorder && type != AppAvatarType.group;

    Widget childWidget;
    if (type == AppAvatarType.group) {
      childWidget = Icon(
        Iconsax.profile_2user5,
        color: AppColors.white,
        size: size * 0.5,
      );
    } else if (type == AppAvatarType.singleUser) {
      childWidget = AppIcon(
        Iconsax.user5,
        color: AppColors.white,
        size: size * 0.55,
      );
    } else {
      final initial = (name != null && name!.isNotEmpty)
          ? name![0].toUpperCase()
          : 'U';
      childWidget = Text(
        initial,
        style: TextStyle(
          color: textColor ?? AppColors.white,
          fontSize: size * 0.42,
          fontWeight: FontWeight.w800,
        ),
      );
    }

    // The icon (or initial) is the default content. If a picture link is
    // given, show the picture and fall back to the icon while it loads or if
    // it can't be loaded.
    Widget content = Center(child: childWidget);
    final link = imageUrl;
    if (link != null && link.trim().isNotEmpty) {
      content = ClipOval(
        child: Image.network(
          link,
          width: size,
          height: size,
          fit: BoxFit.cover,
          cacheWidth: (size * MediaQuery.devicePixelRatioOf(context)).ceil(),
          gaplessPlayback: true,
          frameBuilder: (context, child, frame, wasSynchronouslyLoaded) =>
              frame != null || wasSynchronouslyLoaded
              ? child
              : Center(child: childWidget),
          errorBuilder: (context, error, stack) => Center(child: childWidget),
        ),
      );
    }

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: bg,
        shape: BoxShape.circle,
        border: hasBorder
            ? Border.all(color: AppColors.secondaryDark, width: borderWidth)
            : null,
        boxShadow: hasOffsetShadow
            ? const [
                BoxShadow(
                  color: AppColors.secondaryDark,
                  offset: Offset(0, 3),
                  blurRadius: 0,
                ),
              ]
            : null,
      ),
      child: content,
    );
  }
}

/// A group's photo in a rounded box, for places that draw the group avatar as
/// a rounded square (group cards, home tiles). Shows [fallback], your existing
/// placeholder, when there is no photo or while it loads or fails.
class AppGroupPhoto extends StatelessWidget {
  final String? url;
  final Widget fallback;
  final double? width;
  final double? height;
  final BorderRadius borderRadius;

  const AppGroupPhoto({
    super.key,
    required this.url,
    required this.fallback,
    this.width,
    this.height,
    this.borderRadius = BorderRadius.zero,
  });

  @override
  Widget build(BuildContext context) {
    final link = url;
    if (link == null || link.isEmpty) return fallback;
    return ClipRRect(
      borderRadius: borderRadius,
      child: Image.network(
        link,
        width: width,
        height: height,
        fit: BoxFit.cover,
        loadingBuilder: (context, child, progress) =>
            progress == null ? child : fallback,
        errorBuilder: (context, error, stack) => fallback,
      ),
    );
  }
}

/// Reusable member avatar tokens row matching Figma "A06 Member tokens":
/// 4 overlapping gradient orange-to-peach circles + separate "+3" circle.
class AppMemberTokenCluster extends StatelessWidget {
  final int extraCount;
  final double size;

  const AppMemberTokenCluster({
    super.key,
    this.extraCount = 3,
    this.size = 18.0,
  });

  @override
  Widget build(BuildContext context) {
    const colors = [
      Color(0xFFE24B27),
      Color(0xFFEA7B61),
      Color(0xFFF2A794),
      Color(0xFFF9D2C8),
    ];

    final double overlapStep = size * 0.62;
    final double stackWidth = size + (colors.length - 1) * overlapStep;

    return SizedBox(
      height: size,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: stackWidth,
            height: size,
            child: Stack(
              children: [
                for (int i = 0; i < colors.length; i++)
                  Positioned(
                    left: i * overlapStep,
                    child: Container(
                      width: size,
                      height: size,
                      decoration: BoxDecoration(
                        color: colors[i],
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (extraCount > 0) ...[
            const SizedBox(width: 4),
            Container(
              width: size,
              height: size,
              decoration: const BoxDecoration(
                color: AppColors.primaryOrange,
                shape: BoxShape.circle,
              ),
              child: Center(
                child: Text(
                  '+$extraCount',
                  style: TextStyle(
                    color: AppColors.white,
                    fontSize: size * 0.45,
                    fontWeight: FontWeight.w800,
                    height: 1.0,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Avatar group showing overlapping member avatars with optional "+N" overflow badge.
/// Uses the same overlap spacing pattern (0.62 * size in a Stack + 4px gap for "+N") as [AppMemberTokenCluster].
class AppAvatarGroup extends StatelessWidget {
  final List<String> names;
  final List<String?> imageUrls;
  final int maxVisible;
  final double avatarSize;

  const AppAvatarGroup({
    super.key,
    required this.names,
    this.imageUrls = const [],
    this.maxVisible = 3,
    this.avatarSize = 32.0,
  });

  @override
  Widget build(BuildContext context) {
    final visibleNames = names.take(maxVisible).toList();
    final overflow = names.length - maxVisible;

    if (visibleNames.isEmpty) {
      return const SizedBox.shrink();
    }

    const avatarColors = [
      Color(0xFFE24B27),
      Color(0xFFEA7B61),
      Color(0xFFF2A794),
      Color(0xFF144885),
    ];

    final double overlapStep = avatarSize * 0.62;
    final double stackWidth =
        avatarSize + (visibleNames.length - 1) * overlapStep;

    return SizedBox(
      height: avatarSize,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: stackWidth,
            height: avatarSize,
            child: Stack(
              children: [
                for (int i = 0; i < visibleNames.length; i++)
                  Positioned(
                    left: i * overlapStep,
                    child: Container(
                      width: avatarSize,
                      height: avatarSize,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: AppColors.secondaryDark,
                          width: 1.5,
                        ),
                      ),
                      child: AppAvatar(
                        name: visibleNames[i],
                        imageUrl: i < imageUrls.length ? imageUrls[i] : null,
                        type: AppAvatarType.initials,
                        size: avatarSize,
                        backgroundColor: avatarColors[i % avatarColors.length],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (overflow > 0) ...[
            const SizedBox(width: 4),
            Container(
              width: avatarSize,
              height: avatarSize,
              decoration: BoxDecoration(
                color: AppColors.primaryOrange,
                shape: BoxShape.circle,
                border: Border.all(color: AppColors.secondaryDark, width: 1.5),
              ),
              child: Center(
                child: Text(
                  '+$overflow',
                  style: TextStyle(
                    color: AppColors.white,
                    fontSize: avatarSize * 0.42,
                    fontWeight: FontWeight.w800,
                    height: 1.0,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Overlapping two-letter member tokens with a trailing "+N" label,
/// matching the member stacks on Figma group header and trip cards (05.03).
class AppInitialsTokenRow extends StatelessWidget {
  final List<String> names;
  final int maxVisible;
  final double size;

  const AppInitialsTokenRow({
    super.key,
    required this.names,
    this.maxVisible = 3,
    this.size = 22.0,
  });

  static const _tokenColors = [
    AppColors.semanticYellow,
    AppColors.primaryOrange,
    AppColors.primaryNavy,
    AppColors.secondaryLight,
  ];

  static String initialsOf(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
    final letters = parts.take(2).map((p) => p[0].toUpperCase()).join();
    return letters.isEmpty ? '?' : letters;
  }

  @override
  Widget build(BuildContext context) {
    final visible = names.take(maxVisible).toList();
    if (visible.isEmpty) return const SizedBox.shrink();
    final overflow = names.length - visible.length;
    final double step = size * 0.83;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: size + (visible.length - 1) * step,
          height: size,
          child: Stack(
            children: [
              for (int i = 0; i < visible.length; i++)
                Positioned(
                  left: i * step,
                  child: Container(
                    width: size,
                    height: size,
                    decoration: BoxDecoration(
                      color: _tokenColors[i % _tokenColors.length],
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: AppColors.secondaryDark,
                        width: 1.3,
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      initialsOf(visible[i]),
                      style: TextStyle(
                        color: AppColors.secondaryDark,
                        fontSize: size * 0.34,
                        fontWeight: FontWeight.w700,
                        height: 1.0,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (overflow > 0) ...[
          const SizedBox(width: 6),
          Text(
            '+$overflow',
            style: TextStyle(
              color: AppColors.secondaryDark,
              fontSize: size * 0.46,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ],
    );
  }
}
