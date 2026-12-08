import '../../trips/data/trip_repository.dart';

/// TODO(remove): Temporary sample Going / Pending / Clash data for previewing
/// My Schedule. To remove: set [kUseScheduleSampleData] to false, or delete this
/// file together with its uses in `schedule_repository.dart` and
/// `dev_schedule_preview.dart`.
///
/// Only applied in debug builds and only by the real (non-test) repository.
const bool kUseScheduleSampleData = true;

const String kDemoTripPrefix = 'demo-';

/// Sample trips around the current month. [responses] overrides a trip's
/// response (`going` / `not_going`) after the user accepts or declines.
List<TripModel> demoScheduleTrips({
  DateTime? now,
  Map<String, String> responses = const {},
}) {
  final today = now ?? DateTime.now();
  final y = today.year;
  final m = today.month;

  TripModel trip(
    String id,
    String name,
    String group,
    DateTime start,
    DateTime end,
    String response,
    String destination, {
    TripStatus status = TripStatus.upcoming,
    int going = 4,
    int total = 6,
  }) {
    return TripModel(
      id: '$kDemoTripPrefix$id',
      groupId: '$kDemoTripPrefix-group-$id',
      groupName: group,
      name: name,
      destination: destination,
      startDate: '',
      endDate: '',
      startsAt: start,
      endsAt: end,
      meetingPlace: '',
      description: '',
      isAiGenerated: false,
      status: status,
      myResponse: responses['$kDemoTripPrefix$id'] ?? response,
      goingCount: going,
      participantCount: total,
      members: const [],
      itineraryItems: const [],
    );
  }

  return [
    // Going
    trip('past', 'Batangas Dive', 'Dive Buddies', DateTime(y, m, 4),
        DateTime(y, m, 6), 'going', 'Anilao, Batangas',
        status: TripStatus.completed),
    trip('siargao', 'Siargao Surf Week', 'Island Hoppers', DateTime(y, m, 10),
        DateTime(y, m, 14), 'going', 'General Luna, Siargao',
        going: 6, total: 8),
    trip('bohol', 'Bohol New Year', 'Family', DateTime(y, m, 28),
        DateTime(y, m + 1, 2), 'going', 'Panglao, Bohol',
        going: 7, total: 10),
    // Pending + clash with Siargao
    trip('baguio', 'Baguio Christmas Escape', 'Barkada 2026',
        DateTime(y, m, 12), DateTime(y, m, 16), 'pending', 'Baguio City',
        going: 5, total: 9),
    trip('siquijor', 'Siquijor Retreat', 'Office Lunch Club',
        DateTime(y, m, 13), DateTime(y, m, 14), 'pending',
        'San Juan, Siquijor'),
    // Pending + clash with Bohol
    trip('davao', 'Davao Durian Run', 'Foodies PH', DateTime(y, m, 30),
        DateTime(y, m, 31), 'pending', 'Davao City',
        going: 4, total: 7),
    // Pending, fits your dates
    trip('camiguin', 'Camiguin Weekend', 'Uni Friends', DateTime(y, m, 19),
        DateTime(y, m, 20), 'pending', 'Mambajao, Camiguin',
        going: 3, total: 5),
  ];
}

List<Map<String, dynamic>> demoScheduleInvites() => [
  _invite('baguio', 'Mika', 'Reyes'),
  _invite('siquijor', 'Ria', 'Santos'),
  _invite('davao', 'Jun', 'Cruz'),
  _invite('camiguin', 'Jun', 'Cruz'),
];

Map<String, dynamic> _invite(String id, String first, String last) => {
  'trip_id': '$kDemoTripPrefix$id',
  'organizer_first_name': first,
  'organizer_last_name': last,
  'inviter_first_name': first,
  'inviter_last_name': last,
};
