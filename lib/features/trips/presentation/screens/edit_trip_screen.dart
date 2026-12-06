import 'package:flutter/material.dart';

import '../../../../components/atoms/app_button.dart';
import '../../../../components/organisms/app_top_bar.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_typography.dart';
import '../../../../models/group_models.dart';
import '../../../itinerary/data/place_service.dart';
import '../../data/trip_mappers.dart';
import '../../data/trip_repository.dart'
    show TripInviteFailure, TripMemberModel, TripModel, TripRepository;
import '../widgets/trip_attempt.dart';
import '../widgets/trip_form_widgets.dart';

PreferredSizeWidget _topBar(String title) => PreferredSize(
  preferredSize: const Size.fromHeight(57),
  child: Column(
    children: [
      AppTopBar(title: title),
      const ColoredBox(
        color: AppColors.secondaryDark,
        child: SizedBox(height: 1, width: double.infinity),
      ),
    ],
  ),
);

typedef UpdateTripSubmit = Future<void> Function({
  required String tripId,
  required String name,
  required DateTime startDay,
  required DateTime endDay,
  required String destination,
  required String meetingPlace,
  required String description,
  double? destinationLatitude,
  double? destinationLongitude,
});

/// Map-enabled essentials editor shared by the group and organizer flows.
class EditTripScreen extends StatefulWidget {
  final GroupDetails? group;
  final GroupTrip? groupTrip;
  final TripModel? organizerTrip;
  final PlaceService? placeService;
  final TripRepository? repository;
  final UpdateTripSubmit? onUpdateTrip;

  const EditTripScreen({
    super.key,
    required TripModel trip,
    this.placeService,
    this.repository,
    this.onUpdateTrip,
  }) : group = null,
       groupTrip = null,
       organizerTrip = trip;

  const EditTripScreen.forGroup({
    super.key,
    required GroupDetails group,
    required GroupTrip trip,
    this.placeService,
    this.repository,
    this.onUpdateTrip,
  }) : group = group,
       groupTrip = trip,
       organizerTrip = null;

  @override
  State<EditTripScreen> createState() => _EditTripScreenState();
}

class _EditTripScreenState extends State<EditTripScreen> {
  late final TripRepository _repo =
      widget.repository ?? TripRepository.instance;
  late final TripEssentialsController _essentials;
  late final DateTime? _initialStart;
  late final DateTime? _initialEnd;
  late GroupDetails _participantGroup = widget.group ?? _overviewGroup();
  late Set<String> _selectedIds = {
    for (final member in TripParticipantsPicker.pickable(_participantGroup))
      if (_initialParticipantNames.contains(_nameKey(member.name))) member.id,
  };
  late final Set<String> _initialParticipantIds = {..._selectedIds};
  late final Set<String> _initialParticipantNames = {
    for (final name
        in widget.groupTrip?.memberNames ??
            widget.organizerTrip!.members.map((member) => member.name))
      _nameKey(name),
  };
  bool _saving = false;

  String _nameKey(String name) => name.trim().toLowerCase();

  bool _isOrganizer(TripMemberModel member) =>
      member.role.trim().toLowerCase() == 'organizer';

  GroupDetails _overviewGroup({
    List<TripMemberModel> extraInvitable = const [],
  }) {
    final trip = widget.organizerTrip!;
    final roster = <String, GroupMember>{};
    for (final member in [...trip.members, ...extraInvitable]) {
      final key = _nameKey(member.name);
      roster.putIfAbsent(
        key,
        () => GroupMember(
          id: member.userId.isNotEmpty ? member.userId : 'trip-member:$key',
          name: member.name,
          handle: member.username.isEmpty ? '' : '@${member.username}',
          addedAt: _initialStart ?? DateTime.now(),
          isCurrentUser: _isOrganizer(member),
        ),
      );
    }
    return GroupDetails(
      id: trip.groupId.isNotEmpty ? trip.groupId : trip.id,
      name: trip.groupName,
      inviteCode: '',
      members: roster.values.toList(),
    );
  }

  TripEssentialsController _buildEssentials() {
    final controller = TripEssentialsController(trip: widget.groupTrip);
    final trip = widget.organizerTrip;
    if (trip == null) return controller;

    final start =
        trip.startsAt ??
        parseTripDate(trip.startDate, fallbackYear: trip.sortDate.year);
    final endYear = start?.year ?? trip.sortDate.year;
    var end = trip.endsAt ?? parseTripDate(trip.endDate, fallbackYear: endYear);
    if (trip.endsAt == null &&
        start != null &&
        end != null &&
        end.isBefore(start) &&
        !trip.endDate.contains(',') &&
        DateTime.tryParse(trip.endDate.trim()) == null) {
      end = parseTripDate(trip.endDate, fallbackYear: endYear + 1);
    }

    PlaceResult? destination;
    if (trip.destination.trim().isNotEmpty) {
      destination =
          (trip.destinationLatitude != null &&
              trip.destinationLongitude != null)
          ? PlaceResult(
              id: 'trip-${trip.id}',
              name: trip.destination,
              address: '',
              latitude: trip.destinationLatitude,
              longitude: trip.destinationLongitude,
            )
          : PlaceResult.custom(trip.destination);
    }

    return controller
      ..name.text = trip.name
      ..destination = destination
      ..startDate = start
      ..endDate = end
      ..meetingPlace.text = trip.meetingPlace
      ..description.text = trip.description;
  }

  @override
  void initState() {
    super.initState();
    _essentials = _buildEssentials();
    _initialStart = _essentials.startDate;
    _initialEnd = _essentials.endDate;
    if (widget.organizerTrip != null &&
        widget.onUpdateTrip == null &&
        isSupabaseInitialized()) {
      _loadInvitableMembers();
    }
  }

  Future<void> _loadInvitableMembers() async {
    try {
      final invitable = await _repo.invitableMembers(widget.organizerTrip!.id);
      if (!mounted || invitable.isEmpty) return;
      setState(() {
        _participantGroup = _overviewGroup(extraInvitable: invitable);
      });
    } catch (_) {
      // Non-fatal: current members remain editable.
    }
  }

  @override
  void dispose() {
    _essentials.dispose();
    super.dispose();
  }

  Future<void> _editParticipants() async {
    final ids = await Navigator.of(context).push<Set<String>>(
      MaterialPageRoute(
        builder: (_) => _ParticipantsScreen(
          group: _participantGroup,
          initial: _selectedIds,
          start: _essentials.startDate,
          end: _essentials.endDate,
        ),
      ),
    );
    if (ids != null && mounted) setState(() => _selectedIds = ids);
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    if (_saving || !_essentials.validate()) return;
    setState(() => _saving = true);

    final e = _essentials;
    final updateFn = widget.onUpdateTrip ?? _repo.updateTripDetails;

    if (widget.organizerTrip case final trip?) {
      var inviteFailures = <TripInviteFailure>[];
      final ok = await attemptTripAction(context, () async {
        await updateFn(
          tripId: trip.id,
          name: e.name.text.trim(),
          startDay: e.startDate!,
          endDay: e.endDate!,
          destination: e.destination!.name.trim(),
          meetingPlace: e.meetingPlace.text.trim(),
          description: e.description.text.trim(),
          destinationLatitude: e.destination?.latitude,
          destinationLongitude: e.destination?.longitude,
        );
        if (widget.onUpdateTrip == null && isSupabaseInitialized()) {
          final toInvite = [
            for (final id in _selectedIds)
              if (!_initialParticipantIds.contains(id) &&
                  !id.startsWith('trip-member:'))
                id,
          ];
          if (toInvite.isNotEmpty) {
            inviteFailures = await _repo.invite(trip.id, toInvite);
          }
          for (final id in _initialParticipantIds) {
            if (!_selectedIds.contains(id) && !id.startsWith('trip-member:')) {
              await _repo.removeParticipant(trip.id, id);
            }
          }
        }
      });
      if (!mounted) return;
      if (!ok) {
        setState(() => _saving = false);
        return;
      }
      if (inviteFailures.isNotEmpty) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                'Trip saved, but ${inviteFailures.length} '
                '${inviteFailures.length == 1 ? 'person' : 'people'} '
                'could not be invited.',
              ),
            ),
          );
      }

      final startDate = e.startDate == _initialStart
          ? trip.startDate
          : shortDay(e.startDate!);
      final endDate = e.endDate == _initialEnd
          ? trip.endDate
          : shortDay(e.endDate!);
      final byId = {for (final m in _participantGroup.members) m.id: m};
      final byName = {
        for (final m in trip.members) _nameKey(m.name): m,
      };
      final members = [
        for (final m in trip.members)
          if (_isOrganizer(m)) m,
        for (final id in _selectedIds)
          if (byId[id] case final gm?)
            byName[_nameKey(gm.name)] ??
                TripMemberModel(userId: gm.id, name: gm.name, role: 'Member'),
      ];
      final fallback = trip.copyWith(
        name: e.name.text.trim(),
        destination: e.destination!.name.trim(),
        startDate: startDate,
        endDate: endDate,
        startsAt: e.startDate,
        endsAt: e.endDate,
        fullDateRange: '${longDay(e.startDate!)} - ${longDay(e.endDate!)}',
        sortDate: e.startDate,
        meetingPlace: e.meetingPlace.text.trim(),
        description: e.description.text.trim(),
        members: members,
      );
      Navigator.of(context).pop(_repo.getTripById(trip.id) ?? fallback);
      return;
    }

    final group = widget.group!;
    final trip = widget.groupTrip!;
    final me = group.currentUser ?? GroupMember.me;
    final going = [
      for (final m in TripParticipantsPicker.pickable(group))
        if (_selectedIds.contains(m.id)) m,
    ];
    final updated = trip.copyWith(
      title: e.name.text.trim(),
      location: e.destination!.name.trim(),
      startDate: e.startDate,
      endDate: e.endDate,
      status: trip.status == TripStatus.cancelled
          ? TripStatus.cancelled
          : tripStatusFor(e.startDate!, e.endDate!),
      memberNames: [me.name, for (final m in going) m.name],
      meetingPlace: e.meetingPlace.text.trim(),
      description: e.description.text.trim(),
    );

    final ok = await attemptTripAction(
      context,
      () => updateFn(
        tripId: updated.id,
        name: updated.title,
        startDay: updated.startDate,
        endDay: updated.endDate,
        destination: updated.location,
        meetingPlace: updated.meetingPlace,
        description: updated.description,
        destinationLatitude: e.destination?.latitude,
        destinationLongitude: e.destination?.longitude,
      ),
    );
    if (!mounted) return;
    if (!ok) {
      setState(() => _saving = false);
      return;
    }
    Navigator.of(context).pop(updated);
  }

  @override
  Widget build(BuildContext context) {
    final going = [
      for (final m in TripParticipantsPicker.pickable(_participantGroup))
        if (_selectedIds.contains(m.id)) m.name,
    ];

    return Scaffold(
      backgroundColor: AppColors.white,
      appBar: _topBar('Edit Trip'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 24, 16, 24),
        children: [
          TripEssentialsFields(
            controller: _essentials,
            placeService: widget.placeService,
          ),
          ...[
            const SizedBox(height: 26),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Who\'s coming',
                    style: AppTypography.h4.copyWith(
                      color: AppColors.secondaryDark,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                TextButton(
                  key: const ValueKey('edit-participants'),
                  onPressed: _editParticipants,
                  child: Text(
                    'Edit',
                    style: AppTypography.titleMedium.copyWith(
                      color: AppColors.primaryOrange,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              going.isEmpty ? 'Just you so far.' : 'You, ${going.join(', ')}',
              style: AppTypography.bodySmall.copyWith(color: AppColors.slate),
            ),
          ],
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppButton(
                key: const ValueKey('trip-save'),
                text: 'Save Changes',
                borderRadius: 16,
                customHeight: 50,
                isLoading: _saving,
                onPressed: _save,
              ),
              const SizedBox(height: 18),
              AppButton(
                text: 'Cancel',
                variant: AppButtonVariant.secondary,
                borderRadius: 16,
                customHeight: 50,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Full-screen Who's coming picker used from Edit Trip. Pops with the ids.
class _ParticipantsScreen extends StatefulWidget {
  final GroupDetails group;
  final Set<String> initial;
  final DateTime? start;
  final DateTime? end;

  const _ParticipantsScreen({
    required this.group,
    required this.initial,
    this.start,
    this.end,
  });

  @override
  State<_ParticipantsScreen> createState() => _ParticipantsScreenState();
}

class _ParticipantsScreenState extends State<_ParticipantsScreen> {
  late Set<String> _ids = {...widget.initial};

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.white,
      appBar: _topBar('Who\'s coming?'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 22, 16, 24),
        children: [
          Text(
            kHoldForAvailabilityHint,
            style: AppTypography.bodySmall.copyWith(
              color: AppColors.black,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 16),
          TripParticipantsPicker(
            group: widget.group,
            selectedIds: _ids,
            onChanged: (ids) => setState(() => _ids = ids),
            start: widget.start,
            end: widget.end,
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: AppButton(
            text: 'Done',
            borderRadius: 16,
            customHeight: 50,
            onPressed: () => Navigator.of(context).pop(_ids),
          ),
        ),
      ),
    );
  }
}
