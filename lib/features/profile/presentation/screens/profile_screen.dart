import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../app_routes.dart';
import '../../../../components/molecules/app_toast.dart';
import '../../../../components/organisms/app_bottom_navigation.dart';
import 'package:anotara/components/organisms/floating_messaging_layout.dart';
import '../../../../components/organisms/app_main_top_bar.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_preference_icons.dart';
import '../../../../core/theme/slide_page_route.dart';
import '../../../../models/member_preferences.dart';
import '../../../schedule/data/schedule_repository.dart';
import '../../../schedule/domain/schedule_models.dart';
import '../../../schedule/presentation/screens/my_schedule_screen.dart';
import '../../../../services/account_service.dart';
import '../../../../services/subscription_service.dart';
import '../../../../models/subscription_usage.dart';
import '../../data/profile_repository.dart';
import '../widgets/preference_category.dart';
import '../widgets/profile_widgets.dart';
import 'budget_preference_screen.dart';
import 'preference_detail_screens.dart';
import 'preference_screens.dart';

/// 12.01 — avatar, stats, schedule entry, subscription management and preferences.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({
    super.key,
    this.repository,
    this.scheduleRepository,
    this.accountService,
    this.pickPhoto,
    this.subscriptionService,
  });

  final ProfileRepository? repository;
  final ScheduleRepository? scheduleRepository;
  final AccountService? accountService;
  final Future<AvatarUpload?> Function()? pickPhoto;
  final SubscriptionService? subscriptionService;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  late final ProfileRepository _repo =
      widget.repository ?? ProfileRepository.instance;
  late final ScheduleRepository _scheduleRepo =
      widget.scheduleRepository ?? ScheduleRepository.instance;

  bool _loading = true;
  bool _editingPhoto = false;
  bool _uploadingPhoto = false;
  String? _uploadedAvatarUrl;
  late Future<SubscriptionUsage?> _subscription = _loadSubscription();

  Future<SubscriptionUsage?> _loadSubscription() async {
    try {
      return await (widget.subscriptionService ?? SubscriptionService())
          .fetchUsage();
    } catch (_) {
      return null;
    }
  }

  Future<void> _refresh() async {
    setState(() => _subscription = _loadSubscription());
    await Future.wait([
      _repo.load(force: true),
      _scheduleRepo.load(force: true),
    ]);
    if (mounted) setState(() {});
    final previousUpload = _uploadedAvatarUrl;
    await _repo.load(force: true);
    if (!mounted) return;
    setState(() {
      if (_repo.summary.avatarUrl != null &&
          _uploadedAvatarUrl == previousUpload) {
        _uploadedAvatarUrl = null;
      }
    });
  }

  Future<void> _openSettings() async {
    await Navigator.of(context).pushNamed(AppRoutes.settings);
    if (mounted) await _refresh();
  }

  Future<void> _editAvatar() async {
    if (_editingPhoto) return;
    _editingPhoto = true;
    try {
      final photo = await (widget.pickPhoto ?? AvatarUpload.pickFromGallery)();
      if (!mounted || photo == null) return;
      setState(() => _uploadingPhoto = true);
      final url = await (widget.accountService ?? AccountService()).saveAvatar(
        photo,
      );
      if (!mounted) return;
      setState(() => _uploadedAvatarUrl = url);
      showAppToast(
        context,
        'Profile photo updated.',
        type: AppToastType.success,
      );
    } catch (e) {
      if (!mounted) return;
      showAppToast(
        context,
        e is AccountException
            ? e.message
            : "We couldn't update your photo. Please try again.",
        type: AppToastType.error,
      );
    } finally {
      _editingPhoto = false;
      if (mounted && _uploadingPhoto) setState(() => _uploadingPhoto = false);
    }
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
      SlidePageRoute<void>(
        slideRight: true,
        page: PreferenceViewScreen(category: category, repository: _repo),
      ),
    );
  }

  void _openDetail(PreferenceDetail detail) {
    Navigator.of(context).push(
      SlidePageRoute<void>(
        slideRight: true,
        page: PreferenceDetailViewScreen(detail: detail, repository: _repo),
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
        title: 'Budget Preference',
        value: budgetPreferenceLabel(p),
        icon: Iconsax.wallet_25,
        onTap: () => Navigator.of(context).push(
          SlidePageRoute<void>(
            slideRight: true,
            page: BudgetPreferenceScreen(repository: _repo),
          ),
        ),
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
        onSettingsTap: _openSettings,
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
            padding: const EdgeInsets.only(
              bottom: FloatingMessagingLayout.contentClearance,
            ),
            children: [
              ProfileHeader(
                summary: summary,
                loading: _loading,
                uploadingPhoto: _uploadingPhoto,
                avatarUrl: _uploadedAvatarUrl,
                onEditAvatar: _editAvatar,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(15, 13, 15, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ProfileStatsCard(summary: summary, loading: _loading),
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
                                builder: (_) =>
                                    MyScheduleScreen(repository: _scheduleRepo),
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
                    const ProfileSectionTitle('Current Plan'),
                    const SizedBox(height: 10),
                    FutureBuilder<SubscriptionUsage?>(
                      future: _subscription,
                      builder: (context, snapshot) => ManageSubscriptionCard(
                        usage: snapshot.data,
                        loading:
                            snapshot.connectionState != ConnectionState.done,
                        onManageSubscription: () async {
                          await Navigator.of(
                            context,
                          ).pushNamed(AppRoutes.subscription);
                          if (mounted) {
                            setState(() => _subscription = _loadSubscription());
                          }
                        },
                      ),
                    ),
                    const SizedBox(height: 24),
                    const ProfileSectionTitle('Preferences'),
                    const SizedBox(height: 14),
                    ProfilePreferencesCard(
                      items: _items(prefs),
                      loading: _loading,
                    ),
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
