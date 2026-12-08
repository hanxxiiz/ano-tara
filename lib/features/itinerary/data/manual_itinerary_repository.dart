import 'package:supabase_flutter/supabase_flutter.dart';

/// Data accepted by the existing itinerary RPCs. Times are persisted as UTC.
class ItineraryEntry {
  const ItineraryEntry({
    this.id,
    required this.title,
    this.startsAt,
    this.endsAt,
    this.locationName,
    this.address,
    this.latitude,
    this.longitude,
    this.description,
    this.category,
    this.estimatedCost,
    this.sortOrder = 0,
  });

  final String? id, locationName, address, description, category;
  final String title;
  final DateTime? startsAt, endsAt;
  final double? latitude, longitude, estimatedCost;
  final int sortOrder;

  factory ItineraryEntry.fromJson(Map<String, dynamic> row) => ItineraryEntry(
    id: row['id'] as String,
    title: row['title'] as String,
    startsAt: _parseDate(row['starts_at']),
    endsAt: _parseDate(row['ends_at']),
    locationName: row['location_name'] as String?,
    address: row['address'] as String?,
    description: row['description'] as String?,
    category: row['category'] as String?,
    latitude: (row['latitude'] as num?)?.toDouble(),
    longitude: (row['longitude'] as num?)?.toDouble(),
    estimatedCost: (row['estimated_cost'] as num?)?.toDouble(),
    sortOrder: (row['sort_order'] as num?)?.toInt() ?? 0,
  );

  static DateTime? _parseDate(dynamic value) =>
      value is String ? DateTime.parse(value).toUtc() : null;

  Map<String, dynamic> toRpcParams() => {
    'p_title': title.trim(),
    'p_starts_at': startsAt?.toUtc().toIso8601String(),
    'p_ends_at': endsAt?.toUtc().toIso8601String(),
    'p_location_name': locationName,
    'p_address': address,
    'p_latitude': latitude,
    'p_longitude': longitude,
    'p_description': description,
    'p_category': category,
    'p_estimated_cost': estimatedCost,
    'p_sort_order': sortOrder,
  };
}

/// Uses authenticated Supabase access and the organizer-checked RPCs.
class ManualItineraryRepository {
  ManualItineraryRepository(this.client);
  final SupabaseClient client;

  Future<List<ItineraryEntry>> list(String tripId) async {
    final rows = await client
        .from('itinerary_items')
        .select(
          'id,title,starts_at,ends_at,location_name,address,latitude,longitude,description,category,estimated_cost,sort_order',
        )
        .eq('trip_id', tripId)
        .order('starts_at')
        .order('sort_order')
        .order('id');
    return rows.map(ItineraryEntry.fromJson).toList();
  }

  /// Returns the database ID. Never substitutes a local ID on failure.
  Future<String> create(String tripId, ItineraryEntry entry) async {
    final id = await client.rpc(
      'anotara_add_itinerary_item',
      params: {...entry.toRpcParams(), 'p_trip_id': tripId},
    );
    if (id is! String || id.isEmpty) {
      throw StateError('No itinerary ID returned');
    }
    return id;
  }

  Future<void> update(ItineraryEntry entry) async {
    if (entry.id == null || entry.id!.isEmpty) {
      throw ArgumentError('Entry ID is required');
    }
    final updated = await client.rpc(
      'anotara_update_itinerary_item',
      params: {...entry.toRpcParams(), 'p_item_id': entry.id},
    );
    if (updated != true) throw StateError('Itinerary entry was not updated');
  }

  Future<void> delete(String id) async {
    final deleted = await client.rpc(
      'anotara_delete_itinerary_item',
      params: {'p_item_id': id},
    );
    if (deleted != true) throw StateError('Itinerary entry was not deleted');
  }
}
