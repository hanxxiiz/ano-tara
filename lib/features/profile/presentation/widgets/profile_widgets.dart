import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../components/atoms/app_button.dart';
import '../../../../components/atoms/app_icon.dart';
import '../../../../components/atoms/app_tap_bounce.dart';
import '../../../../components/atoms/app_skeleton.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_typography.dart';
import '../../../../models/subscription_usage.dart';
import '../../../subscription/presentation/widgets/subscription_widgets.dart'
    show formatLongDate;
import '../../data/profile_repository.dart';

const _ink = AppColors.secondaryDark;
const _hardShadow = [BoxShadow(color: _ink, offset: Offset(0, 4))];

/// Navy banner with the round avatar overlapping its bottom edge.
class ProfileHeader extends StatelessWidget {
  const ProfileHeader({
    super.key,
    required this.summary,
    this.avatarUrl,
    this.onEditAvatar,
    this.loading = false,
    this.uploadingPhoto = false,
  });

  final ProfileSummary summary;
  final String? avatarUrl;
  final VoidCallback? onEditAvatar;
  final bool loading;
  final bool uploadingPhoto;

  static const _bannerHeight = 135.0;
  static const _avatarSize = 121.0;
  static const _avatarTop = 39.0;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        SizedBox(
          height: _avatarTop + _avatarSize + 4,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.topCenter,
            children: [
              Container(
                height: _bannerHeight,
                decoration: const BoxDecoration(
                  color: AppColors.primaryNavy,
                  border: Border(bottom: BorderSide(color: _ink, width: 2)),
                ),
              ),
              Positioned(
                top: _avatarTop,
                child: SizedBox(
                  width: _avatarSize + 10,
                  height: _avatarSize,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      if (loading)
                        const AppSkeleton(
                          label: 'Loading profile photo',
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: Color(0xFFE4E4E4),
                              shape: BoxShape.circle,
                            ),
                            child: SizedBox.square(dimension: _avatarSize),
                          ),
                        )
                      else
                        _Avatar(
                          summary: summary,
                          url: avatarUrl ?? summary.avatarUrl,
                          size: _avatarSize,
                        ),
                      if (!loading && onEditAvatar != null)
                        Positioned(
                          left: 95,
                          top: 77,
                          child: _EditAvatarButton(
                            onTap: uploadingPhoto ? null : onEditAvatar,
                            uploading: uploadingPhoto,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        if (loading)
          const AppSkeleton(
            label: 'Loading profile details',
            child: Column(
              children: [
                AppSkeletonBox(width: 128, height: 24),
                SizedBox(height: 2),
                AppSkeletonBox(width: 82, height: 15),
              ],
            ),
          )
        else ...[
          Text(
            summary.fullName,
            textAlign: TextAlign.center,
            style: AppTypography.h4.copyWith(
              fontWeight: FontWeight.w700,
              color: const Color(0xFF18191F),
            ),
          ),
          const SizedBox(height: 2),
          if (summary.username.isNotEmpty)
            Text(
              '@${summary.username}',
              style: AppTypography.bodySmall.copyWith(
                fontSize: 11,
                color: _ink,
              ),
            ),
        ],
      ],
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.summary, required this.url, required this.size});

  final ProfileSummary summary;
  final String? url;
  final double size;

  @override
  Widget build(BuildContext context) {
    final url = this.url;
    final initials = summary.fullName
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .take(2)
        .map((p) => p[0].toUpperCase())
        .join();
    final fallback = Center(
      child: Text(
        initials.isEmpty ? '?' : initials,
        style: AppTypography.h1.copyWith(fontSize: 40, color: _ink),
      ),
    );
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: const Color(0xFFFFBD12),
        border: Border.all(color: _ink, width: 2),
        boxShadow: _hardShadow,
      ),
      alignment: Alignment.center,
      child: url != null && url.isNotEmpty
          ? ClipOval(
              child: SizedBox.expand(
                child: Image.network(
                  url,
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                  errorBuilder: (_, _, _) => fallback,
                ),
              ),
            )
          : fallback,
    );
  }
}

class _EditAvatarButton extends StatelessWidget {
  const _EditAvatarButton({this.onTap, required this.uploading});

  final VoidCallback? onTap;
  final bool uploading;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: onTap != null,
      liveRegion: uploading,
      label: uploading ? 'Uploading profile photo' : 'Edit profile photo',
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: const Color(0xFFD9D9D9),
            border: Border.all(color: _ink, width: 2),
            boxShadow: _hardShadow,
          ),
          alignment: Alignment.center,
          child: uploading
              ? const SizedBox.square(
                  dimension: 17,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const AppIcon(Iconsax.edit_25, size: 17, color: _ink),
        ),
      ),
    );
  }
}

/// Trips | Groups | Active Trips card.
class ProfileStatsCard extends StatelessWidget {
  const ProfileStatsCard({
    super.key,
    required this.summary,
    this.loading = false,
  });

  final ProfileSummary summary;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    Widget stat(String value, String label) => Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (loading)
              const AppSkeletonBox(width: 22, height: 26)
            else
              Text(value, style: AppTypography.h2.copyWith(height: 1.1)),
            const SizedBox(height: 4),
            Text(
              label,
              textAlign: TextAlign.center,
              style: AppTypography.bodySmall.copyWith(
                fontSize: 12,
                color: _ink,
              ),
            ),
          ],
        ),
      ),
    );
    const divider = VerticalDivider(width: 2, thickness: 2, color: _ink);

    final card = Container(
      constraints: const BoxConstraints(minHeight: 66),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: _ink, width: 2),
        boxShadow: _hardShadow,
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            stat('${summary.trips}', 'Trips'),
            divider,
            stat('${summary.groups}', 'Groups'),
            divider,
            stat('${summary.activeTrips}', 'Active Trips'),
          ],
        ),
      ),
    );
    return loading
        ? AppSkeleton(label: 'Loading profile stats', child: card)
        : card;
  }
}

class ManageSubscriptionCard extends StatelessWidget {
  const ManageSubscriptionCard({
    super.key,
    required this.onManageSubscription,
    this.usage,
    this.loading = false,
  });

  final VoidCallback onManageSubscription;
  final SubscriptionUsage? usage;
  final bool loading;

  BoxDecoration get _decoration => BoxDecoration(
    color: Colors.white,
    borderRadius: BorderRadius.circular(16),
    border: Border.all(color: _ink, width: 2),
    boxShadow: _hardShadow,
  );

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: _decoration,
        child: AppSkeleton(
          label: 'Loading current plan',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AppSkeletonBox(width: 75, height: 10),
                        SizedBox(height: 6),
                        AppSkeletonBox(width: 100, height: 24),
                      ],
                    ),
                  ),
                  AppSkeletonBox(width: 46, height: 46, radius: 13),
                ],
              ),
              const SizedBox(height: 8),
              const AppSkeletonBox(width: 145, height: 13),
              const SizedBox(height: 6),
              const AppSkeletonBox(height: 8),
              const SizedBox(height: 8),
              const Divider(height: 1, color: Color(0xFFC8C2DA)),
              const SizedBox(height: 8),
              const Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AppSkeletonBox(width: 75, height: 10),
                        SizedBox(height: 5),
                        AppSkeletonBox(width: 90, height: 16),
                      ],
                    ),
                  ),
                  AppSkeletonBox(width: 120, height: 44, radius: 12),
                ],
              ),
            ],
          ),
        ),
      );
    }
    final planId = usage?.effectivePlanId();
    final isFree = planId == 'free';
    final end = !isFree ? usage?.periodEnd?.toLocal() : null;
    final remaining = end?.difference(DateTime.now());
    final days = remaining == null
        ? null
        : (remaining.inSeconds / 86400).ceil().clamp(0, 999999);
    final duration = usage?.periodStart == null || end == null
        ? 0
        : end.difference(usage!.periodStart!).inSeconds;
    final fraction = remaining == null
        ? 0.0
        : (remaining.inSeconds /
                  (duration > 0
                      ? duration
                      : const Duration(days: 30).inSeconds))
              .clamp(0.0, 1.0);
    final badgeColor = switch (planId) {
      'plus' => const Color(0xFFFBE0D7),
      'trip_pass' => const Color(0xFFFFEFA8),
      _ => const Color(0xFFDCE7F6),
    };
    final crownColor = switch (planId) {
      'plus' => AppColors.primaryOrange,
      'trip_pass' => AppColors.semanticYellow,
      _ => AppColors.primaryNavy,
    };
    final name = usage == null
        ? 'Unavailable'
        : isFree
        ? 'Free'
        : usage!.planName;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: _decoration,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'YOUR PLAN',
                      style: AppTypography.caption.copyWith(
                        color: AppColors.primaryNavy,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1,
                      ),
                    ),
                    Text(
                      name,
                      style: AppTypography.h2.copyWith(
                        color: _ink,
                        fontSize: 26,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: badgeColor,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(Iconsax.crown_15, color: crownColor, size: 25),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (isFree) ...[
            Text(
              'Exploring for free',
              style: AppTypography.titleMedium.copyWith(
                color: _ink,
                fontWeight: FontWeight.w800,
              ),
            ),
            Text(
              "Upgrade whenever you're ready",
              style: AppTypography.caption.copyWith(
                color: AppColors.primaryNavy,
              ),
            ),
          ] else if (days != null) ...[
            Text.rich(
              TextSpan(
                style: AppTypography.titleMedium.copyWith(
                  color: _ink,
                  fontWeight: FontWeight.w900,
                ),
                children: [
                  TextSpan(
                    text: '$days',
                    style: AppTypography.h3.copyWith(
                      color: _ink,
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  TextSpan(text: days == 1 ? ' day left' : ' days left'),
                ],
              ),
            ),
            const SizedBox(height: 5),
            Container(
              height: 12,
              decoration: BoxDecoration(
                border: Border.all(color: _ink, width: 2),
                borderRadius: BorderRadius.circular(8),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: fraction,
                  minHeight: 8,
                  backgroundColor: const Color(0xFFE0E0E7),
                  valueColor: const AlwaysStoppedAnimation<Color>(
                    AppColors.semanticYellow,
                  ),
                ),
              ),
            ),
          ] else
            Text('Plan details unavailable', style: AppTypography.bodySmall),
          const SizedBox(height: 8),
          const Divider(height: 1, color: Color(0xFFC8C2DA)),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'VALID UNTIL',
                      style: AppTypography.caption.copyWith(
                        color: AppColors.primaryNavy,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1,
                      ),
                    ),
                    Text(
                      isFree
                          ? 'No expiry'
                          : end != null
                          ? formatLongDate(end)
                          : '?',
                      style: AppTypography.titleMedium.copyWith(
                        color: _ink,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
              AppButton(
                key: const ValueKey('manage-subscription'),
                text: 'Manage Plan',
                isFullWidth: false,
                customHeight: 44,
                borderRadius: 12,
                iconTrailing: const Icon(
                  Icons.arrow_forward,
                  size: 18,
                  color: Colors.white,
                ),
                onPressed: onManageSubscription,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class ProfileSectionTitle extends StatelessWidget {
  const ProfileSectionTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) =>
      Text(text, style: AppTypography.h4.copyWith(fontWeight: FontWeight.w700));
}

/// Entry-point card on the Profile screen leading to My Schedule.
class ProfileScheduleCard extends StatelessWidget {
  const ProfileScheduleCard({
    super.key,
    required this.pendingCount,
    required this.clashCount,
    required this.onTap,
  });

  final int pendingCount;
  final int clashCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AppTapBounce(
      key: const ValueKey('profile-my-schedule'),
      onTap: onTap,
      builder: (context, pressed) => Container(
        decoration: BoxDecoration(
          color: AppColors.white,
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: _ink, width: 2),
          boxShadow: pressed
              ? const [BoxShadow(color: _ink, offset: Offset(0, 2))]
              : _hardShadow,
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 18, 14),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: AppColors.primaryNavy,
                  borderRadius: BorderRadius.circular(12),
                ),
                alignment: Alignment.center,
                child: const AppIcon(
                  Iconsax.calendar_1,
                  size: 24,
                  color: AppColors.white,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'My Schedule',
                      style: AppTypography.titleLarge.copyWith(
                        color: _ink,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 5),
                    if (pendingCount > 0 || clashCount > 0)
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          if (pendingCount > 0)
                            _ScheduleEntryPill(
                              label:
                                  '$pendingCount ${pendingCount == 1 ? 'invite' : 'invites'}',
                              backgroundColor: AppColors.highlightYellow,
                              textColor: const Color(0xFF7A5900),
                            ),
                          if (clashCount > 0)
                            _ScheduleEntryPill(
                              label: '$clashCount clash',
                              backgroundColor: const Color(0xFFFCE3DA),
                              textColor: const Color(0xFFC73D1C),
                            ),
                        ],
                      )
                    else
                      Text(
                        'View your trips calendar',
                        style: AppTypography.bodySmall.copyWith(
                          color: AppColors.slate,
                          fontSize: 12.5,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const Icon(Icons.chevron_right_rounded, size: 24, color: _ink),
            ],
          ),
        ),
      ),
    );
  }
}

class _ScheduleEntryPill extends StatelessWidget {
  const _ScheduleEntryPill({
    required this.label,
    required this.backgroundColor,
    required this.textColor,
  });

  final String label;
  final Color backgroundColor;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        label,
        style: AppTypography.badge.copyWith(
          color: textColor,
          fontSize: 11.5,
          letterSpacing: 0,
        ),
      ),
    );
  }
}

/// One row of the Preferences card.
class ProfilePreferenceItem {
  const ProfilePreferenceItem({
    required this.title,
    required this.value,
    this.icon,
    this.svgAsset,
    this.onTap,
    this.isEmpty = false,
  });

  final String title;
  final String value;
  final IconData? icon;
  final String? svgAsset;
  final VoidCallback? onTap;

  /// True when nothing is set for this row. The value then shows muted,
  /// with an icon in front.
  final bool isEmpty;
}

class ProfilePreferencesCard extends StatelessWidget {
  const ProfilePreferencesCard({
    super.key,
    required this.items,
    this.loading = false,
  });

  final List<ProfilePreferenceItem> items;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final card = Container(
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _ink, width: 2),
        boxShadow: _hardShadow,
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: Column(
          children: [
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0)
                const Divider(
                  height: 1,
                  thickness: 1,
                  color: Color(0xFFD9D9D9),
                ),
              if (loading)
                const SizedBox(
                  height: 79,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(16, 0, 20, 0),
                    child: Row(
                      children: [
                        AppSkeletonBox(width: 48, height: 46),
                        SizedBox(width: 21),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 6,
                            children: [
                              AppSkeletonBox(width: 148, height: 16),
                              AppSkeletonBox(width: 108, height: 12),
                            ],
                          ),
                        ),
                        AppSkeletonBox(width: 16, height: 16),
                      ],
                    ),
                  ),
                )
              else
                _PreferenceRow(item: items[i]),
            ],
          ],
        ),
      ),
    );
    return loading
        ? AppSkeleton(label: 'Loading preferences', child: card)
        : card;
  }
}

class _PreferenceRow extends StatelessWidget {
  const _PreferenceRow({required this.item});

  final ProfilePreferenceItem item;

  @override
  Widget build(BuildContext context) {
    final iconWidget = item.svgAsset != null
        ? SvgPicture.asset(
            item.svgAsset!,
            width: 26,
            height: 26,
            colorFilter: const ColorFilter.mode(
              AppColors.white,
              BlendMode.srcIn,
            ),
          )
        : AppIcon(
            item.icon ?? Iconsax.setting_25,
            size: 26,
            color: AppColors.white,
          );

    return InkWell(
      key: ValueKey('profile-pref-${item.title}'),
      onTap: item.onTap,
      child: SizedBox(
        height: 79,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 20, 0),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 46,
                decoration: BoxDecoration(
                  color: AppColors.primaryOrange,
                  borderRadius: BorderRadius.circular(8),
                ),
                alignment: Alignment.center,
                child: iconWidget,
              ),
              const SizedBox(width: 21),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      style: AppTypography.titleLarge.copyWith(
                        color: AppColors.black,
                      ),
                    ),
                    const SizedBox(height: 2),
                    if (item.isEmpty)
                      Row(
                        children: [
                          const Icon(
                            Iconsax.minus_cirlce,
                            size: 15,
                            color: AppColors.slate,
                          ),
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              item.value,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.bodyMedium.copyWith(
                                fontSize: 13,
                                color: AppColors.slate,
                              ),
                            ),
                          ),
                        ],
                      )
                    else
                      Text(
                        item.value,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.bodyMedium.copyWith(
                          fontSize: 13,
                          color: AppColors.black,
                        ),
                      ),
                  ],
                ),
              ),
              // Read-only rows have no tap action, so no chevron.
              if (item.onTap != null) ...[
                const SizedBox(width: 8),
                const Icon(
                  Icons.chevron_right_rounded,
                  size: 22,
                  color: Color(0xFF1E1E1E),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
