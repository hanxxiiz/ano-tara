import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../app_routes.dart';
import '../../../../components/atoms/app_skeleton.dart';
import '../../../../components/molecules/app_toast.dart';
import '../../../../components/organisms/app_bottom_navigation.dart';
import '../../../../components/organisms/app_main_top_bar.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_preference_icons.dart';
import '../../../../models/member_preferences.dart';
import '../../../../screens/onboarding/onboarding_steps.dart' show formatPeso;
import '../../../schedule/data/schedule_repository.dart';
import '../../../schedule/domain/schedule_models.dart';
import '../../../schedule/presentation/screens/my_schedule_screen.dart';
import '../../data/profile_repository.dart';
import '../widgets/preference_category.dart';
import '../widgets/profile_widgets.dart';
import 'preference_detail_screens.dart';
import 'preference_screens.dart';

/// 12.01 — avatar, stats, schedule entry, subscription management and preferences.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({
    super.key,
    this.repository,
    this.scheduleRepository,
  });

  final ProfileRepository? repository;
  final ScheduleRepository? scheduleRepository;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  late final ProfileRepository _repo =
      widget.repository ?? ProfileRepository.instance;
  late final ScheduleRepository _scheduleRepo =
      widget.scheduleRepository ?? ScheduleRepository.instance;

  /// True until saved preferences have been fetched once.
  bool _loading = true;

  Future<void> _refresh() async {
    await Future.wait([
      _repo.load(force: true),
      _scheduleRepo.load(force: true),
    ]);
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _scheduleRepo.load(force: true);
    _repo.load().whenComplete(() {
      if (mounted) setState(() => _loading = false);
    });
  }

  void _openCategory(PreferenceCategory category) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            PreferenceViewScreen(category: category, repository: _repo),
      ),
    );
  }

  void _openDetail(PreferenceDetail detail) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            PreferenceDetailViewScreen(detail: detail, repository: _repo),
      ),
    );
  }

  String _list(List<String> values) =>
      values.isEmpty ? 'None selected' : values.join(', ');

  List<ProfilePreferenceItem> _items(MemberPreferences p) {
    final pace = p.travelPace;
    return [
      ProfilePreferenceItem(
        title: PreferenceCategory.activities.title,
        value: _list(p.activities),
        icon: Iconsax.sun_15,
        onTap: () => _openCategory(PreferenceCategory.activities),
      ),
      ProfilePreferenceItem(
        title: PreferenceCategory.dietary.title,
        value: _list(p.dietaryPreferences),
        svgAsset: AppPreferenceIcons.assets['Food Trips'],
        onTap: () => _openCategory(PreferenceCategory.dietary),
      ),
      ProfilePreferenceItem(
        title: PreferenceCategory.allergies.title,
        value: _list(p.allergies),
        svgAsset: AppPreferenceIcons.assets['Seafood'],
        onTap: () => _openCategory(PreferenceCategory.allergies),
      ),
      ProfilePreferenceItem(
        title: PreferenceDetail.budget.title,
        value: formatPeso(p.budget),
        icon: Iconsax.wallet_25,
        onTap: () => _openDetail(PreferenceDetail.budget),
      ),
      ProfilePreferenceItem(
        title: PreferenceDetail.pace.title,
        value: pace == null || pace.isEmpty
            ? 'Not set'
            : '${pace[0].toUpperCase()}${pace.substring(1)}',
        icon: Iconsax.wind_25,
        onTap: () => _openDetail(PreferenceDetail.pace),
      ),
      ProfilePreferenceItem(
        title: PreferenceDetail.notes.title,
        value: p.notes.isEmpty ? 'No notes yet' : p.notes,
        icon: Iconsax.note_25,
        onTap: () => _openDetail(PreferenceDetail.notes),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final summary = _repo.summary;
    return Scaffold(
      backgroundColor: AppColors.white,
      appBar: AppMainTopBar(
        onProfileTap: () {},
        onNotificationTap: () =>
            Navigator.of(context).pushNamed(AppRoutes.notifications),
      ),
      body: ValueListenableBuilder<MemberPreferences>(
        valueListenable: _repo.preferences,
        builder: (context, prefs, _) => RefreshIndicator(
          onRefresh: _refresh,
          color: AppColors.primaryNavy,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.only(bottom: 28),
            children: [
              ProfileHeader(
                summary: summary,
                onEditAvatar: () =>
                    showAppToast(context, 'Photo editing is coming soon.'),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(15, 13, 15, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ProfileStatsCard(summary: summary),
                    const SizedBox(height: 28),
                    const ProfileSectionTitle('Schedule'),
                    const SizedBox(height: 14),
                    ValueListenableBuilder<ScheduleSummary>(
                      valueListenable: _scheduleRepo.summaryNotifier,
                      builder: (context, schedule, _) => ProfileScheduleCard(
                        pendingCount: schedule.pendingCount,
                        clashCount: schedule.clashingInviteCount,
                        onTap: () {
                          if (widget.scheduleRepository != null) {
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => MyScheduleScreen(
                                  repository: _scheduleRepo,
                                ),
                              ),
                            );
                          } else {
                            Navigator.of(
                              context,
                            ).pushNamed(AppRoutes.mySchedule);
                          }
                        },
                      ),
                    ),
                    const SizedBox(height: 28),
                    const ProfileSectionTitle('Manage Subscription Plan'),
                    const SizedBox(height: 10),
                    ManageSubscriptionCard(
                      onManageSubscription: () => Navigator.of(
                        context,
                      ).pushNamed(AppRoutes.subscription),
                    ),
                    const SizedBox(height: 24),
                    const ProfileSectionTitle('Preferences'),
                    const SizedBox(height: 14),
                    if (_loading)
                      AppSkeleton(
                        label: 'Loading preferences',
                        child: Column(
                          spacing: 14,
                          children: List.generate(
                            4,
                            (_) => const Row(
                              spacing: 12,
                              children: [
                                AppSkeletonBox(
                                  width: 44,
                                  height: 44,
                                  radius: 12,
                                ),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    spacing: 8,
                                    children: [
                                      AppSkeletonBox(width: 120, height: 14),
                                      AppSkeletonBox(height: 12),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      )
                    else
                      ProfilePreferencesCard(items: _items(prefs)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: const AppBottomNavigation(currentIndex: 4),
    );
  }
}
