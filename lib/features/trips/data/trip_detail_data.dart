import '../domain/trip_view_models.dart' as history;
import 'trip_repository.dart';
import 'trip_expense_preview.dart';

history.TripDetailData tripDetailData(TripModel trip) {
  final members = [
    for (final (index, member) in trip.members.indexed)
      history.TripMemberResponse(
        id: '${trip.id}:$index',
        fullName: member.name,
        username: '',
        status: member.role.trim().toLowerCase() == 'organizer'
            ? history.TripMemberRsvp.going
            : history.TripMemberRsvp.pending,
      ),
  ];
  final goingCount = members
      .where((member) => member.status == history.TripMemberRsvp.going)
      .length;
  final dates = [for (final day in trip.days) day.dateLabel];
  return history.TripDetailData(
    id: trip.id,
    title: trip.name,
    location: trip.destination,
    about: trip.description,
    status: switch (trip.status) {
      TripStatus.upcoming => history.TripStatus.upcoming,
      TripStatus.ongoing => history.TripStatus.ongoing,
      TripStatus.completed => history.TripStatus.completed,
      TripStatus.cancelled => history.TripStatus.cancelled,
    },
    memberInitials: [
      for (final member in trip.members.take(3)) member.initials,
    ],
    extraMemberCount: (trip.members.length - 3).clamp(0, trip.members.length),
    totalDays: trip.totalDays,
    currentDay: trip.currentDay,
    shortDayDates: dates,
    fullDayDates: dates,
    fullDateRange: trip.fullDateRange,
    cancellationReason: trip.cancellationReason,
    meetingPointName: trip.meetingPlace,
    meetingPointAddress: '',
    itineraryEntries: [
      for (final entry in trip.itineraryItems)
        history.TripItineraryEntry(
          id: entry.id,
          dayNumber: entry.dayNumber,
          type: switch (entry.category.toLowerCase()) {
            'accommodation' ||
            'stay' ||
            'check-in' => history.TripEntryType.accommodation,
            'dining' || 'food' => history.TripEntryType.dining,
            _ => history.TripEntryType.activity,
          },
          categoryLabel: entry.category,
          title: entry.title,
          placeName: entry.placeName,
          location: entry.location,
          rating: entry.rating ?? 0,
          startTime: entry.startTime,
          endTime: entry.endTime,
          notes: entry.notes,
        ),
    ],
    expenses: previewExpensesFor(trip),
    memberResponses: members,
    respondedCount: goingCount,
    totalInvitedCount: members.length,
    goingCount: goingCount,
    notGoingCount: 0,
    noResponseCount: members.length - goingCount,
    mapMembers: const [],
  );
}
