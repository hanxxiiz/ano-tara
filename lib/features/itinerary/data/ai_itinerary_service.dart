import 'package:supabase_flutter/supabase_flutter.dart';

import '../../trips/data/trip_repository.dart';

/// What the organizer asked the AI to plan (07.17 / 07.18).
enum AiPlanScope { thisDay, wholeTrip }

/// Everything the AI needs to draft suggestions for a trip.
class AiItineraryRequest {
  final String? tripId;
  final String destination;

  /// Number of days in the trip (Day 1 … Day [dayCount]).
  final int dayCount;

  /// 1-based day the user was viewing when they opened the sheet.
  final int selectedDay;
  final AiPlanScope scope;

  /// Entries already on the itinerary. The AI must only fill free time
  /// around these and never replace them.
  final List<ItineraryItemModel> existingItems;

  const AiItineraryRequest({
    this.tripId,
    required this.destination,
    required this.dayCount,
    required this.selectedDay,
    required this.scope,
    this.existingItems = const [],
  });

  /// Days the AI is allowed to add suggestions to.
  List<int> get targetDays => scope == AiPlanScope.thisDay
      ? [selectedDay]
      : List<int>.generate(dayCount, (i) => i + 1);

  Map<String, dynamic> toJson() => {
    if (tripId != null) 'trip_id': tripId,
    'selected_day': selectedDay,
    'scope': scope == AiPlanScope.thisDay ? 'day' : 'trip',
  };
}

/// One AI-proposed itinerary entry shown on the review screen (08.06).
class AiItinerarySuggestion {
  final String id;
  final int dayNumber;

  /// Display category, e.g. "Food", "Activity", "Place".
  final String category;
  final String title;
  final String location;
  final String startTime;
  final String endTime;
  final double? latitude;
  final double? longitude;
  final List<String> warnings;
  final String reason;
  final String? mealType;
  final bool provisional;

  const AiItinerarySuggestion({
    required this.id,
    required this.dayNumber,
    required this.category,
    required this.title,
    required this.location,
    required this.startTime,
    required this.endTime,
    this.latitude,
    this.longitude,
    this.warnings = const [],
    this.reason = '',
    this.mealType,
    this.provisional = false,
  });

  String get timeRange => '$startTime - $endTime';

  factory AiItinerarySuggestion.fromJson(
    Map<String, dynamic> json, {
    List<String> warnings = const [],
  }) {
    String str(String key, [String fallback = '']) =>
        (json[key] ?? fallback).toString();
    return AiItinerarySuggestion(
      id: str('id', 'ai-${DateTime.now().microsecondsSinceEpoch}'),
      dayNumber: int.tryParse(str('day_number', '1')) ?? 1,
      category: str('category', 'Activity'),
      title: str('title'),
      location: str('location'),
      startTime: str('start_time'),
      endTime: str('end_time'),
      latitude: (json['latitude'] as num?)?.toDouble(),
      longitude: (json['longitude'] as num?)?.toDouble(),
      warnings: {...warnings, ..._strings(json['warnings'])}.toList(),
      reason: str('reason'),
      mealType: json['meal_type'] as String?,
      provisional: json['provisional'] == true,
    );
  }

  ItineraryItemModel toItineraryItem({String? tripId}) => ItineraryItemModel(
    id: id,
    tripId: tripId,
    category: category,
    placeName: title,
    location: location,
    title: title,
    startTime: startTime,
    endTime: endTime,
    dayNumber: dayNumber,
    latitude: latitude,
    longitude: longitude,
  );
}

List<String> _strings(Object? value) =>
    value is List ? value.whereType<String>().toList() : const [];

class AiItineraryDayReview {
  final int dayNumber;
  final List<String> warnings;
  final List<String> unresolvedRequirements;

  const AiItineraryDayReview({
    required this.dayNumber,
    this.warnings = const [],
    this.unresolvedRequirements = const [],
  });
}

/// Review metadata survives empty days and removal of individual suggestions.
class AiItineraryDraft {
  final List<AiItinerarySuggestion> suggestions;
  final List<AiItineraryDayReview> days;
  final List<String> warnings;
  final bool partial;

  const AiItineraryDraft({
    required this.suggestions,
    this.days = const [],
    this.warnings = const [],
    this.partial = false,
  });

  factory AiItineraryDraft.fromJson(
    Map<String, dynamic> json, {
    List<int>? targetDays,
  }) {
    if (json['suggestions'] is! List) {
      throw const AiItineraryException(
        'We got an unexpected response from the AI. Please try again.',
      );
    }
    final suggestions = (json['suggestions'] as List)
        .whereType<Map>()
        .map(
          (item) =>
              AiItinerarySuggestion.fromJson(Map<String, dynamic>.from(item)),
        )
        .where(
          (item) => targetDays == null || targetDays.contains(item.dayNumber),
        )
        .toList();
    final days = <AiItineraryDayReview>[];
    if (json['days'] is List) {
      for (final day in (json['days'] as List).whereType<Map>()) {
        final number = int.tryParse('${day['day_number']}');
        if (number == null ||
            (targetDays != null && !targetDays.contains(number))) {
          continue;
        }
        days.add(
          AiItineraryDayReview(
            dayNumber: number,
            warnings: _strings(day['warnings']),
            unresolvedRequirements: day['unresolved_requirements'] is List
                ? (day['unresolved_requirements'] as List)
                      .whereType<Map>()
                      .map((item) => item['message'])
                      .whereType<String>()
                      .toList()
                : const [],
          ),
        );
      }
    }
    return AiItineraryDraft(
      suggestions: suggestions,
      days: days,
      warnings: _strings(json['warnings']),
      partial: json['partial'] == true,
    );
  }
}

/// Thrown when itinerary generation fails. [message] is shown to the user.
class AiItineraryException implements Exception {
  final String message;
  final bool isQuotaExceeded;
  const AiItineraryException(this.message, {this.isQuotaExceeded = false});

  @override
  String toString() => 'AiItineraryException: $message';
}

/// Source of AI itinerary suggestions. Swap the implementation passed to the
/// flow (see [defaultAiItineraryService]) without touching the UI.
abstract class AiItineraryService {
  Future<List<AiItinerarySuggestion>> generate(AiItineraryRequest request);
}

/// Optional richer contract keeps existing injected/local services compatible.
abstract class AiItineraryDraftService implements AiItineraryService {
  Future<AiItineraryDraft> generateDraft(AiItineraryRequest request);
}

/// Calls the Supabase Edge Function `generate-itinerary`.
///
/// Expected response body: `{ "suggestions": [ { day_number, category, title,
/// location, start_time, end_time }, ... ] }`.
class SupabaseAiItineraryService implements AiItineraryDraftService {
  final String functionName;
  const SupabaseAiItineraryService({this.functionName = 'generate-itinerary'});

  @override
  Future<List<AiItinerarySuggestion>> generate(
    AiItineraryRequest request,
  ) async => (await generateDraft(request)).suggestions;

  @override
  Future<AiItineraryDraft> generateDraft(AiItineraryRequest request) async {
    try {
      final response = await Supabase.instance.client.functions.invoke(
        functionName,
        body: request.toJson(),
      );
      final data = response.data;
      if (data is! Map) {
        throw const AiItineraryException(
          'We got an unexpected response from the AI. Please try again.',
        );
      }
      return AiItineraryDraft.fromJson(
        Map<String, dynamic>.from(data),
        targetDays: request.targetDays,
      );
    } on AiItineraryException {
      rethrow;
    } on FunctionException catch (error) {
      final details = error.details;
      if (details is Map &&
          details['code'] == 'quota_exceeded:ai_generations') {
        throw const AiItineraryException(
          'You have reached your AI generation limit for this plan period.',
          isQuotaExceeded: true,
        );
      }
      final message = details is Map ? details['error'] : null;
      const safeMessages = {
        'Authentication required',
        'Organizer permission required',
        'Invalid trip ID',
        'No participating members',
        'Trip destination and valid dates are required',
        'Trips must be between 1 and 14 days',
        'Invalid selected day',
        'Invalid generation scope',
        'Trip dates are required for day planning',
        'Unable to start generation; check permissions and your AI quota.',
        'Service is not configured',
        'The map service is temporarily rate limited. Please try again later.',
        'Unable to generate a verified draft. Please try again.',
      };
      if (message is String && safeMessages.contains(message)) {
        throw AiItineraryException(message);
      }
      throw AiItineraryException(
        error.status == 0
            ? 'Could not reach the itinerary service. Check your connection.'
            : 'Itinerary service error (HTTP ${error.status}). Please try again.',
      );
    } catch (_) {
      throw const AiItineraryException(
        'Something went wrong while creating your itinerary. '
        'Check your connection and try again.',
      );
    }
  }
}

/// Local stand-in used until the `generate-itinerary` Edge Function exists.
/// Set [failNextRequests] to exercise the failure screen.
class MockAiItineraryService implements AiItineraryService {
  final Duration latency;
  int failNextRequests;

  MockAiItineraryService({
    this.latency = const Duration(seconds: 4),
    this.failNextRequests = 0,
  });

  static const _templates = [
    ('Food', 'Breakfast at a local café', '8:00 AM', '9:00 AM'),
    ('Activity', 'Island hopping tour', '9:30 AM', '12:00 PM'),
    ('Food', 'Seafood lunch by the beach', '12:30 PM', '1:30 PM'),
    ('Place', 'Explore the town plaza', '2:00 PM', '4:00 PM'),
    ('Activity', 'Sunset at the beach', '5:00 PM', '6:30 PM'),
    ('Food', 'Group dinner', '7:00 PM', '8:30 PM'),
  ];

  @override
  Future<List<AiItinerarySuggestion>> generate(
    AiItineraryRequest request,
  ) async {
    await Future<void>.delayed(latency);
    if (failNextRequests > 0) {
      failNextRequests--;
      throw const AiItineraryException(
        'Something went wrong while creating your itinerary. '
        'Check your connection and try again.',
      );
    }

    final suggestions = <AiItinerarySuggestion>[];
    for (final day in request.targetDays) {
      // Leave time already taken by existing entries alone.
      final taken = request.existingItems
          .where((i) => i.dayNumber == day)
          .map((i) => i.startTime)
          .toSet();
      var index = 0;
      for (final t in _templates) {
        if (taken.contains(t.$3)) continue;
        suggestions.add(
          AiItinerarySuggestion(
            id: 'ai-$day-${index++}-${DateTime.now().microsecondsSinceEpoch}',
            dayNumber: day,
            category: t.$1,
            title: t.$2,
            location: request.destination,
            startTime: t.$3,
            endTime: t.$4,
          ),
        );
      }
    }
    return suggestions;
  }
}

/// Service the AI flow uses when none is injected.
AiItineraryService defaultAiItineraryService =
    const SupabaseAiItineraryService();
