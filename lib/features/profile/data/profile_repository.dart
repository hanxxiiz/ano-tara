import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../models/member_preferences.dart';
import '../../../services/account_service.dart';
import '../../../services/preferences_service.dart';
import '../../groups/presentation/widgets/data/group_repository.dart';
import '../../trips/data/trip_repository.dart';

/// Header data for the Profile screen.
class ProfileSummary {
  const ProfileSummary({
    required this.fullName,
    required this.username,
    this.avatarUrl,
    this.trips = 0,
    this.groups = 0,
    this.activeTrips = 0,
  });

  final String fullName;
  final String username;
  final String? avatarUrl;
  final int trips;
  final int groups;
  final int activeTrips;
}

/// Shared state for the Profile screen and the preference view/edit screens.
///
/// Saves update [preferences] right away so every screen reflects the change,
/// then sync to `member_preferences` in Supabase on a best-effort basis.
class ProfileRepository {
  ProfileRepository({PreferencesService? service})
    : _service = service ?? PreferencesService();

  static final ProfileRepository instance = ProfileRepository();

  final PreferencesService _service;

  final ValueNotifier<MemberPreferences> preferences =
      ValueNotifier<MemberPreferences>(const MemberPreferences());

  bool _loaded = false;
  int _groupCount = 0;
  PersonalInfo? _personalInfo;
  String? _personalInfoUserId;

  Future<void> _loadPersonalInfo() async {
    try {
      final auth = Supabase.instance.client.auth;
      final id = auth.currentUser?.id;
      if (id == null) return;
      final info = await AccountService().loadPersonalInfo();
      if (auth.currentUser?.id != id) return;
      _personalInfo = info;
      _personalInfoUserId = id;
    } catch (e) {
      debugPrint('Profile details load skipped: $e');
    }
  }

  /// Profile metadata and counts from the existing trip and group repositories.
  ProfileSummary get summary {
    try {
      final user = Supabase.instance.client.auth.currentUser;
      if (user != null) {
        final info = _personalInfoUserId == user.id ? _personalInfo : null;
        final meta = user.userMetadata ?? const {};
        final first = (info?.firstName ?? meta['first_name'] ?? '')
            .toString()
            .trim();
        final last = (info?.lastName ?? meta['last_name'] ?? '')
            .toString()
            .trim();
        final name = '$first $last'.trim();
        final full = name.isEmpty
            ? (meta['full_name'] ?? '').toString().trim()
            : name;
        final username =
            (info?.username.isNotEmpty == true
                    ? info!.username
                    : meta['username'] ?? user.email?.split('@').first ?? '')
                .toString()
                .trim();
        return ProfileSummary(
          fullName: full.isNotEmpty ? full : username,
          username: username,
          avatarUrl: info?.avatarUrl ?? meta['avatar_url']?.toString(),
          trips: TripRepository.instance.tripsNotifier.value.length,
          groups: _groupCount,
          activeTrips: TripRepository.instance.tripsNotifier.value
              .where((trip) => trip.status == TripStatus.ongoing)
              .length,
        );
      }
    } catch (_) {
      // Supabase not initialized.
    }
    return const ProfileSummary(fullName: 'Traveler', username: '');
  }

  /// Loads saved preferences once. Keeps the current value on failure.
  Future<void> load({bool force = false}) async {
    final personalInfo = _loadPersonalInfo();
    try {
      await _loadPreferencesAndCounts(force: force);
    } finally {
      await personalInfo;
    }
  }

  Future<void> _loadPreferencesAndCounts({required bool force}) async {
    if (_loaded && !force) return;
    _loaded = true;
    _groupCount = 0;
    try {
      final saved = await _service.load();
      if (saved != null) preferences.value = saved;
    } catch (e) {
      debugPrint('Profile preferences load skipped: $e');
    }
    try {
      await TripRepository.instance.loadPersistedTrips();
    } catch (e) {
      debugPrint('Profile trip counts load skipped: $e');
    }
    try {
      _groupCount = (await GroupRepository().myGroupsDetailed()).length;
    } catch (e) {
      debugPrint('Profile group counts load skipped: $e');
    }
  }

  /// Applies [updated] locally, then tries to save it to Supabase.
  /// Returns false if the remote save failed (the local change is kept).

  Future<void> save(MemberPreferences updated) async {
    await _service.save(updated);
    preferences.value = updated;
  }
}
