import 'package:flutter/material.dart';

import '../../../../core/theme/slide_page_route.dart';
import 'package:anotara/components/molecules/app_toast.dart';

import '../../../../components/organisms/app_top_bar.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_typography.dart';
import '../../../../models/member_preferences.dart';
import '../../data/profile_repository.dart';
import '../widgets/preference_category.dart';
import 'preference_screens.dart';

const _ink = AppColors.secondaryDark;
const _hardShadow = [BoxShadow(color: _ink, offset: Offset(0, 4))];
const _notesHint = 'I prefer morning activities, and I love cafes...';

/// Profile details with separate view and edit screens.
enum PreferenceDetail {
  pace(
    title: 'Travel Pace',
    heading: 'How do you usually like to travel?',
    subtitle: 'Choose the pace that feels right to you.',
  ),
  notes(
    title: 'Additional Notes',
    heading: 'Anything else we should keep in mind\nwhen planning for you?',
    subtitle: 'Revise any details you want your group to know.',
  );

  const PreferenceDetail({
    required this.title,
    required this.heading,
    required this.subtitle,
  });

  final String title;
  final String heading;
  final String subtitle;

  String get editTitle => 'Edit $title';
}

/// Read-only view with the yellow Edit pill.
class PreferenceDetailViewScreen extends StatelessWidget {
  const PreferenceDetailViewScreen({
    super.key,
    required this.detail,
    this.repository,
  });

  final PreferenceDetail detail;
  final ProfileRepository? repository;

  ProfileRepository get _repo => repository ?? ProfileRepository.instance;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.white,
      appBar: AppTopBar(
        title: detail.title,
        actions: [
          PreferenceEditPill(
            onTap: () => Navigator.of(context).push(
              InstantPageRoute<bool>(
                builder: (_) => PreferenceDetailEditScreen(
                  detail: detail,
                  repository: _repo,
                ),
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: ValueListenableBuilder<MemberPreferences>(
              valueListenable: _repo.preferences,
              builder: (context, prefs, _) => ListView(
                padding: preferencePagePadding,
                children: [
                  PreferenceQuestion.text(
                    heading: detail.heading,
                    subtitle: detail.subtitle,
                  ),
                  const SizedBox(height: 30),
                  switch (detail) {
                    PreferenceDetail.pace => TravelPacePicker(
                      pace: prefs.travelPace,
                    ),
                    PreferenceDetail.notes => PreferenceSpecifyBox(
                      text: prefs.notes,
                      height: 395,
                      hint: _notesHint,
                    ),
                  },
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Editable version with Save Changes and Cancel.
class PreferenceDetailEditScreen extends StatefulWidget {
  const PreferenceDetailEditScreen({
    super.key,
    required this.detail,
    this.repository,
  });

  final PreferenceDetail detail;
  final ProfileRepository? repository;

  @override
  State<PreferenceDetailEditScreen> createState() =>
      _PreferenceDetailEditScreenState();
}

class _PreferenceDetailEditScreenState
    extends State<PreferenceDetailEditScreen> {
  late final ProfileRepository _repo =
      widget.repository ?? ProfileRepository.instance;
  String? _pace;
  late final TextEditingController _notes;
  bool _saving = false;

  PreferenceDetail get _detail => widget.detail;

  @override
  void initState() {
    super.initState();
    final prefs = _repo.preferences.value;
    _pace = prefs.travelPace;
    _notes = TextEditingController(text: prefs.notes);
  }

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    setState(() => _saving = true);

    final current = _repo.preferences.value;
    final updated = switch (_detail) {
      PreferenceDetail.pace => current.copyWith(travelPace: _pace),
      PreferenceDetail.notes => current.copyWith(notes: _notes.text.trim()),
    };

    try {
      await _repo.save(updated);
      if (!mounted) return;
      showAppToast(context, '${_detail.title} updated.');
      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not save preferences: $error')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.white,
      appBar: AppTopBar(title: _detail.editTitle),
      body: PreferenceEditBody(
        saving: _saving,
        onSave: _save,
        content: ListView(
          padding: preferencePagePadding,
          children: [
            PreferenceQuestion.text(
              heading: _detail.heading,
              subtitle: _detail.subtitle,
            ),
            const SizedBox(height: 30),
            switch (_detail) {
              PreferenceDetail.pace => TravelPacePicker(
                pace: _pace,
                onChanged: (v) => setState(() => _pace = v),
              ),
              PreferenceDetail.notes => PreferenceSpecifyBox(
                controller: _notes,
                height: 395,
                hint: _notesHint,
                maxLength: 500,
                fieldKey: const ValueKey('pref-notes'),
              ),
            },
          ],
        ),
      ),
    );
  }
}

/// Relaxed / Balanced / Packed cards. Read-only when [onChanged] is null.
class TravelPacePicker extends StatelessWidget {
  const TravelPacePicker({super.key, required this.pace, this.onChanged});

  /// A [TravelPace] name, or null.
  final String? pace;
  final ValueChanged<String>? onChanged;

  static const _cards = [
    (
      TravelPace.relaxed,
      'Relaxed',
      'Slow mornings, spontaneous plans, and plenty of time to unwind.',
      Icons.air_rounded,
    ),
    (
      TravelPace.balanced,
      'Balanced',
      'A healthy mix of activities and downtime to recharge.',
      Icons.hourglass_bottom_rounded,
    ),
    (
      TravelPace.packed,
      'Packed',
      'Make the most of every moment with a full itinerary.',
      Icons.timer_rounded,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (value, title, description, icon) in _cards) ...[
          _PaceCard(
            key: ValueKey('pace-${value.name}'),
            title: title,
            description: description,
            icon: icon,
            isSelected: pace == value.name,
            onTap: onChanged == null ? null : () => onChanged!(value.name),
          ),
          const SizedBox(height: 16),
        ],
      ],
    );
  }
}

class _PaceCard extends StatelessWidget {
  const _PaceCard({
    super.key,
    required this.title,
    required this.description,
    required this.icon,
    required this.isSelected,
    this.onTap,
  });

  final String title;
  final String description;
  final IconData icon;
  final bool isSelected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(15);
    final foreground = isSelected ? AppColors.white : _ink;

    return Semantics(
      label: title,
      selected: isSelected,
      button: onTap != null,
      child: Container(
        decoration: BoxDecoration(borderRadius: radius, boxShadow: _hardShadow),
        child: Material(
          color: isSelected ? AppColors.primaryNavy : AppColors.white,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: radius,
            side: const BorderSide(color: _ink, width: 2),
          ),
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(11),
              child: Row(
                children: [
                  Container(
                    width: 72,
                    height: 72,
                    decoration: BoxDecoration(
                      color: AppColors.primaryOrange,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(icon, color: AppColors.white, size: 32),
                  ),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: AppTypography.titleLarge.copyWith(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: foreground,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          description,
                          style: AppTypography.bodySmall.copyWith(
                            fontSize: 12,
                            height: 1.3,
                            color: foreground,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, color: foreground),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
