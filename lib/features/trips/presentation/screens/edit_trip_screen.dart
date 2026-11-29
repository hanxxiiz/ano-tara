import 'package:flutter/material.dart';

import '../../../../components/atoms/app_button.dart';
import '../../../../components/organisms/app_top_bar.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_typography.dart';
import '../../../../models/group_models.dart';
import '../../../itinerary/data/place_service.dart';
import '../../data/trip_repository.dart'
    show TripMemberModel, TripModel, TripRepository;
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

/// Map-enabled essentials editor shared by the group and organizer flows.
class EditTripScreen extends StatefulWidget {
  final GroupDetails? group;
  final GroupTrip? groupTrip;
  final TripModel? organizerTrip;
  final PlaceService? placeService;
  final TripRepository? repository;

  const EditTripScreen({super.key, required TripModel trip, this.placeService})
    : group = null,
      groupTrip = null,
      organizerTrip = trip,
      repository = null;

  const EditTripScreen.forGroup({
    super.key,
    required GroupDetails group,
    required GroupTrip trip,
    this.placeService,
    this.repository,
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
  late final GroupDetails _participantGroup = widget.group ?? _overviewGroup();
  late final Map<String, TripMemberModel> _knownOverviewMembers = {
    for (final member in _repo.knownTripMembers(widget.organizerTrip!))
      _nameKey(member.name): member,
  };
  late Set<String> _selectedIds = {
    for (final member in TripParticipantsPicker.pickable(_participantGroup))
      if (_initialParticipantNames.contains(_nameKey(member.name))) member.id,
  };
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

  GroupDetails _overviewGroup() {
    final trip = widget.organizerTrip!;
    final isSampleGroup = GroupSummary.sampleList().any(
      (group) => _nameKey(group.name) == _nameKey(trip.groupName),
    );
    final sample = isSampleGroup ? GroupDetails.sample(trip.groupName) : null;
    final roster = <String, GroupMember>{
      for (final member in sample?.members ?? const <GroupMember>[])
        if (!member.isCurrentUser) _nameKey(member.name): member,
    };
    for (final member in _knownOverviewMembers.values) {
      final key = _nameKey(member.name);
      if (_isOrganizer(member) || !roster.containsKey(key)) {
        roster[key] = GroupMember(
          id: 'trip-member:$key',
          name: member.name,
          handle: '',
          addedAt: _initialStart ?? DateTime.now(),
          isCurrentUser: _isOrganizer(member),
        );
      }
    }
    return GroupDetails(
      id: trip.id,
      name: trip.groupName,
      inviteCode: '',
      members: roster.values.toList(),
      availability: sample?.availability ?? const {},
    );
  }

  TripEssentialsController _buildEssentials() {
    final controller = TripEssentialsController(trip: widget.groupTrip);
    final trip = widget.organizerTrip;
    if (trip == null) return controller;

    final start = parseTripDate(
      trip.startDate,
      fallbackYear: trip.sortDate.year,
    );
    final endYear = start?.year ?? trip.sortDate.year;
    var end = parseTripDate(trip.endDate, fallbackYear: endYear);
    if (start != null &&
        end != null &&
        end.isBefore(start) &&
        !trip.endDate.contains(',') &&
        DateTime.tryParse(trip.endDate.trim()) == null) {
      end = parseTripDate(trip.endDate, fallbackYear: endYear + 1);
    }
    return controller
      ..name.text = trip.name
      ..destination = trip.destination.trim().isEmpty
          ? null
          : PlaceResult.custom(trip.destination)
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
    final e = _essentials;
    if (widget.organizerTrip case final trip?) {
      final selected = {
        for (final member in TripParticipantsPicker.pickable(_participantGroup))
          if (_selectedIds.contains(member.id)) _nameKey(member.name): member,
      };
      final members = [
        for (final member in trip.members)
          if (_isOrganizer(member) ||
              selected.containsKey(_nameKey(member.name)))
            member,
        for (final member in selected.values)
          if (!_initialParticipantNames.contains(_nameKey(member.name)))
            _knownOverviewMembers[_nameKey(member.name)] ??
                TripMemberModel(name: member.name, role: 'Member'),
      ];
      final startDate = e.startDate == _initialStart
          ? trip.startDate
          : formatTripDate(e.startDate!);
      final endDate = e.endDate == _initialEnd
          ? trip.endDate
          : formatTripDate(e.endDate!);
      final datesChanged =
          startDate != trip.startDate || endDate != trip.endDate;
      Navigator.of(context).pop(
        trip.copyWith(
          name: e.name.text.trim(),
          destination: e.destination!.name.trim(),
          startDate: startDate,
          endDate: endDate,
          fullDateRange: datesChanged
              ? '$startDate - $endDate'
              : trip.fullDateRange,
          sortDate: e.startDate == _initialStart ? trip.sortDate : e.startDate,
          meetingPlace: e.meetingPlace.text.trim(),
          description: e.description.text.trim(),
          members: members,
        ),
      );
      return;
    }
    setState(() => _saving = true);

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

    await _repo.updateTripDetails(
      tripId: updated.id,
      name: updated.title,
      destination: updated.location,
      startDate: formatTripDate(updated.startDate),
      endDate: formatTripDate(updated.endDate),
      meetingPlace: updated.meetingPlace,
      description: updated.description,
      members: [
        TripMemberModel(name: me.name, role: 'Organizer'),
        for (final m in going) TripMemberModel(name: m.name, role: 'Member'),
      ],
    );
    if (mounted) Navigator.of(context).pop(updated);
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
