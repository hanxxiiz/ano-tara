import '../domain/trip_view_models.dart';
import 'trip_repository.dart' show TripModel;

/// Temporary expense records for previewing the UI. Changes last for this run.
final _sessionExpenses = <String, List<TripExpenseItem>>{};

List<TripExpenseItem> previewExpensesFor(TripModel trip) {
  return _sessionExpenses.putIfAbsent(trip.id, () {
    if (trip.id != 'seed-trip-1' || trip.members.isEmpty) return [];
    final members = trip.members.take(3).toList();
    return [
      for (final (day, category, title, share) in [
        (2, 'Food', 'Seafood dinner', 450.0),
        (2, 'Transport', 'Ferry tickets', 320.0),
        (3, 'Activity', 'Island hopping', 750.0),
      ])
        TripExpenseItem(
          id: 'preview-${trip.id}-$title',
          dayNumber: day,
          category: category,
          title: title,
          totalAmount: share * members.length,
          paidByName: members.first.name,
          isPaidByYou: trip.isOrganizer,
          settlements: [
            for (final (index, member) in members.indexed)
              TripExpenseSettlement(
                id: '${trip.id}:$index',
                memberName: member.name,
                isCurrentUser: index == 0 && trip.isOrganizer,
                isPaidAtPurchase: index == 0,
                amount: share,
                isSettled: index < 2,
              ),
          ],
        ),
    ];
  });
}

void savePreviewExpenses(String tripId, List<TripExpenseItem> expenses) {
  _sessionExpenses[tripId] = List.of(expenses);
}
