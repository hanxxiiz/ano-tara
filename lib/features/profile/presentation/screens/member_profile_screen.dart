import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../components/atoms/app_skeleton.dart';
import '../../../../components/molecules/app_empty_state.dart';
import '../../../../components/organisms/app_top_bar.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_preference_icons.dart';
import '../../../../models/group_models.dart';
import '../../../../models/member_preferences.dart';
import '../../../../screens/onboarding/onboarding_steps.dart' show formatPeso;
import '../../../../services/preferences_service.dart';
import '../../data/profile_repository.dart';
import '../widgets/preference_category.dart';
import '../widgets/profile_widgets.dart';

/// Read-only profile of another group member. Same layout as the Profile
/// screen, without editing, stats or plan details.
class MemberProfileScreen extends StatefulWidget {
  const MemberProfileScreen({
    super.key,
    required this.member,
    this.loadPreferences,
  });

  final GroupMember member;

  /// Fetches the member's preferences. Defaults to Supabase; tests can
  /// pass their own.
  final Future<MemberPreferences?> Function(String userId)? loadPreferences;

  @override
  State<MemberProfileScreen> createState() => _MemberProfileScreenState();
}

class _MemberProfileScreenState extends State<MemberProfileScreen> {
  bool _loading = true;
  MemberPreferences? _prefs;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    MemberPreferences? prefs;
    var failed = false;
    try {
      final load = widget.loadPreferences ?? PreferencesService().loadFor;
      prefs = await load(widget.member.id);
    } catch (e) {
      debugPrint('Member preferences load skipped: $e');
      failed = true;
    }
    if (!mounted) return;
    setState(() {
      _prefs = prefs;
      _failed = failed;
      _loading = false;
    });
  }

  String _list(List<String> values) =>
      values.isEmpty ? 'None selected' : values.join(', ');

  List<ProfilePreferenceItem> _items(MemberPreferences p) {
    final pace = p.travelPace;
    return [
      ProfilePreferenceItem(
        title: PreferenceCategory.activities.title,
        value: _list(p.activities),
        isEmpty: p.activities.isEmpty,
        icon: Iconsax.sun_15,
      ),
      ProfilePreferenceItem(
        title: PreferenceCategory.dietary.title,
        value: _list(p.dietaryPreferences),
        isEmpty: p.dietaryPreferences.isEmpty,
        svgAsset: AppPreferenceIcons.assets['Food Trips'],
      ),
      ProfilePreferenceItem(
        title: PreferenceCategory.allergies.title,
        value: _list(p.allergies),
        isEmpty: p.allergies.isEmpty,
        svgAsset: AppPreferenceIcons.assets['Seafood'],
      ),
      ProfilePreferenceItem(
        title: 'Budget',
        value: formatPeso(p.budget),
        icon: Iconsax.wallet_25,
      ),
      ProfilePreferenceItem(
        title: 'Travel Pace',
        value: pace == null || pace.isEmpty
            ? 'Not set'
            : '${pace[0].toUpperCase()}${pace.substring(1)}',
        isEmpty: pace == null || pace.isEmpty,
        icon: Iconsax.wind_25,
      ),
      ProfilePreferenceItem(
        title: 'Notes',
        value: p.notes.isEmpty ? 'No notes yet' : p.notes,
        isEmpty: p.notes.isEmpty,
        icon: Iconsax.note_25,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final member = widget.member;
    final summary = ProfileSummary(
      fullName: member.name,
      username: member.handle.replaceFirst(RegExp(r'^@+'), ''),
    );
    final prefs = _prefs;

    return Scaffold(
      backgroundColor: AppColors.white,
      appBar: const AppTopBar(title: 'Profile'),
      body: RefreshIndicator(
        color: AppColors.primaryNavy,
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(bottom: 28),
          children: [
            ProfileHeader(summary: summary),
            Padding(
              padding: const EdgeInsets.fromLTRB(15, 28, 15, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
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
                              AppSkeletonBox(width: 44, height: 44, radius: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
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
                  else if (_failed)
                    const AppEmptyState(
                      icon: Iconsax.warning_2,
                      title: 'Could not load preferences',
                      message: 'Pull down to try again.',
                    )
                  else if (prefs == null)
                    AppEmptyState(
                      icon: Iconsax.user_search5,
                      title: 'Still packing their bags',
                      message:
                          "${member.name.split(' ').first} hasn't shared travel preferences yet.",
                    )
                  else
                    ProfilePreferencesCard(items: _items(prefs)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
