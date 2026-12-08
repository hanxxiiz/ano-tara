import '../domain/trip_view_models.dart' as history;
import 'trip_expense_preview.dart';
import 'trip_mappers.dart';
import 'trip_repository.dart';

history.TripDetailData tripDetailData(TripModel trip) {
  final members = [
    for (final member in trip.members)
      history.TripMemberResponse(
        id: member.userId,
        fullName: member.name,
        username: member.username.isEmpty ? '' : '@${member.username}',
        status: switch (member.response) {
          'going' => history.TripMemberRsvp.going,
          'not_going' => history.TripMemberRsvp.notGoing,
          _ => history.TripMemberRsvp.pending,
        },
      ),
  ];
  int count(history.TripMemberRsvp status) =>
      members.where((member) => member.status == status).length;
  final going = count(history.TripMemberRsvp.going);
  final notGoing = count(history.TripMemberRsvp.notGoing);
  final dates = daysBetween(trip.startsAt, trip.endsAt);
  final cancelledAt = trip.cancelledAt;

  return history.TripDetailData(
    id: trip.id,
    groupName: trip.groupName,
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
    shortDayDates: [for (final d in dates) shortDay(d)],
    fullDayDates: [for (final d in dates) weekdayDay(d)],
    fullDateRange: trip.fullDateRange,
    cancelledByText: cancelledAt == null
        ? null
        : 'Cancelled on ${longDay(cancelledAt)}',
    cancellationReason: trip.cancellationReason,
    meetingPointName: trip.meetingPlace,
    meetingPointAddress: trip.meetingAddress,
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
    respondedCount: going + notGoing,
    totalInvitedCount: members.length,
    goingCount: going,
    notGoingCount: notGoing,
    noResponseCount: members.length - going - notGoing,
    mapMembers: const [],
  );
}
