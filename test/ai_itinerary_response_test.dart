import 'dart:convert';
import 'dart:io';

import 'package:anotara/components/atoms/app_button.dart';
import 'package:anotara/features/itinerary/data/ai_itinerary_service.dart';
import 'package:anotara/features/itinerary/data/manual_itinerary_repository.dart';
import 'package:anotara/features/itinerary/presentation/screens/ai_itinerary_flow_screen.dart';
import 'package:anotara/features/itinerary/presentation/widgets/itinerary_widgets.dart';
import 'package:anotara/features/trips/data/trip_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Map<String, dynamic> serverResponse() =>
    jsonDecode(
          File('test/fixtures/ai_itinerary_response.json').readAsStringSync(),
        )
        as Map<String, dynamic>;

class _DraftService implements AiItineraryDraftService {
  final AiItineraryDraft draft;
  _DraftService(this.draft);

  @override
  Future<AiItineraryDraft> generateDraft(AiItineraryRequest request) async =>
      draft;
  @override
  Future<List<AiItinerarySuggestion>> generate(AiItineraryRequest request) =>
      throw StateError('The review flow must use the rich response contract');
}

class _SaveBackend extends ManualItineraryRepository {
  final List<ItineraryEntry> saved = [];
  _SaveBackend()
    : super(
        SupabaseClient(
          'https://example.test',
          'test',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        ),
      );
  @override
  Future<String> create(String tripId, ItineraryEntry entry) async {
    saved.add(entry);
    return 'saved-${saved.length}';
  }
}

const _request = AiItineraryRequest(
  tripId: 'trip',
  destination: 'Baguio',
  dayCount: 2,
  selectedDay: 1,
  scope: AiPlanScope.wholeTrip,
);

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  test(
    'generation sends only trip ID and scope; existing entries come from the authorized database',
    () {
      expect(_request.toJson(), {
        'trip_id': 'trip',
        'selected_day': 1,
        'scope': 'trip',
      });
    },
  );

  test(
    'actual Edge response parses seven stops while saved notes remain empty for the user',
    () async {
      final draft = AiItineraryDraft.fromJson(serverResponse());
      expect(draft.suggestions, hasLength(7));
      expect(
        draft.suggestions.where((item) => item.mealType != null),
        hasLength(3),
      );
      expect(draft.partial, isFalse);
      final meal = draft.suggestions.first;
      expect(meal.provisional, isTrue);
      expect(
        meal.warnings.any(
          (warning) => warning.contains('not confirmed allergy-safe'),
        ),
        isTrue,
      );
      final item = meal.toItineraryItem(tripId: 'trip');
      expect(item.notes, isEmpty);
      final backend = _SaveBackend();
      final repository = TripRepository.forTesting(itineraryBackend: backend);
      final saved = await repository.saveManualItineraryItem(
        tripId: 'trip',
        date: DateTime(2027, 1, 15),
        category: item.category,
        placeName: item.placeName,
        location: item.location,
        title: item.title,
        startTime: item.startTime,
        endTime: item.endTime,
        notes: item.notes,
        latitude: item.latitude,
        longitude: item.longitude,
        dayNumber: item.dayNumber,
      );
      expect(backend.saved.single.description, item.notes);
      expect(backend.saved.single.startsAt, DateTime(2027, 1, 15, 7));
      expect(saved.latitude, meal.latitude);
      expect(saved.notes, isEmpty);
      await backend.client.dispose();
    },
  );

  test(
    'day filtering, empty partial days and legacy responses are supported without global warning duplication',
    () {
      final json = serverResponse();
      json['partial'] = true;
      (json['days'] as List).add({
        'day_number': 2,
        'warnings': ['Day two warning'],
        'unresolved_requirements': [
          {'type': 'lunch', 'message': 'Lunch remains unfilled.'},
        ],
      });
      json['warnings'] = ['Request-wide limitation'];
      final draft = AiItineraryDraft.fromJson(json, targetDays: [2]);
      expect(draft.suggestions, isEmpty);
      expect(draft.days.single.dayNumber, 2);
      expect(draft.days.single.unresolvedRequirements, [
        'Lunch remains unfilled.',
      ]);
      expect(draft.warnings, ['Request-wide limitation']);
      expect(draft.partial, isTrue);
      final legacy = AiItineraryDraft.fromJson({
        'suggestions': [
          {'id': 'old', 'day_number': 1, 'title': 'Legacy place'},
        ],
        'warnings': ['Legacy warning'],
      });
      expect(legacy.suggestions.single.title, 'Legacy place');
      expect(legacy.suggestions.single.warnings, isEmpty);
      expect(legacy.warnings, ['Legacy warning']);
      expect(
        () => AiItineraryDraft.fromJson({}),
        throwsA(isA<AiItineraryException>()),
      );
    },
  );

  Future<void> pumpReview(
    WidgetTester tester,
    AiItineraryDraft draft, {
    Future<List<ItineraryItemModel>> Function(List<ItineraryItemModel>)? save,
  }) async {
    tester.view.physicalSize = const Size(390, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: AiItineraryFlowScreen(
          request: _request,
          service: _DraftService(draft),
          saveItems: save,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'recommendations show clean cards without generated commentary; removed stops are excluded and notes stay empty',
    (tester) async {
      final draft = AiItineraryDraft.fromJson(serverResponse());
      List<ItineraryItemModel> saved = [];
      await pumpReview(
        tester,
        draft,
        save: (items) async {
          saved = items;
          return items;
        },
      );
      expect(
        find.textContaining('Selected for the breakfast window'),
        findsNothing,
      );
      expect(find.textContaining('TomTom identifies'), findsNothing);
      expect(find.textContaining('Planned meal:'), findsNothing);
      expect(find.text('Provisional recommendation'), findsNothing);
      expect(find.textContaining('not confirmed allergy-safe'), findsNothing);
      final last = draft.suggestions.last;
      await tester.scrollUntilVisible(
        find.byKey(ValueKey('remove-${last.id}')),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('remove-${last.id}')));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(saved, hasLength(6));
      expect(saved.any((item) => item.id == last.id), isFalse);
      expect(saved.every((item) => item.notes.isEmpty), isTrue);
      expect(find.text('AI Suggestions Added'), findsOneWidget);
    },
  );

  testWidgets(
    'only the first AI notice appears on every day, including empty partial days',
    (tester) async {
      final first = AiItinerarySuggestion.fromJson({
        'id': 'one',
        'day_number': 1,
        'title': 'First day visit',
        'warnings': ['Only this venue needs review'],
      });
      final draft = AiItineraryDraft(
        suggestions: [first],
        partial: true,
        warnings: const ['Some provider information was unavailable.'],
        days: const [
          AiItineraryDayReview(
            dayNumber: 2,
            warnings: ['Day two travel needs review'],
            unresolvedRequirements: ['Lunch remains unfilled.'],
          ),
        ],
      );
      await pumpReview(tester, draft);
      expect(find.byType(AiNoticeBox), findsOneWidget);
      expect(find.text('AI-generated itinerary'), findsOneWidget);
      expect(find.text('Day 1 review'), findsNothing);
      expect(find.textContaining('Some provider information'), findsNothing);
      expect(find.text('Only this venue needs review'), findsNothing);
      expect(find.textContaining('Day two travel'), findsNothing);
      await tester.tap(find.bySemanticsLabel('Next day'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Day two travel needs review'),
        findsNothing,
      );
      expect(find.textContaining('Lunch remains unfilled.'), findsNothing);
      expect(find.byType(AiNoticeBox), findsOneWidget);
      expect(find.text('AI-generated itinerary'), findsOneWidget);
      expect(find.text('Day 2 review'), findsNothing);
      expect(find.text('Only this venue needs review'), findsNothing);
      expect(find.text('First day visit'), findsNothing);
      // The remaining day-one recommendation can still be saved from this day.
      expect(
        tester
            .widget<AppButton>(find.widgetWithText(AppButton, 'Save'))
            .isDisabled,
        isFalse,
      );
    },
  );

  testWidgets(
    'empty provider-limited response retains the first notice and disables saving',
    (tester) async {
      final draft = AiItineraryDraft(
        suggestions: const [],
        partial: true,
        days: const [
          AiItineraryDayReview(
            dayNumber: 1,
            unresolvedRequirements: [
              'Breakfast remains unfilled: no suitable verified venue.',
            ],
          ),
        ],
      );
      await pumpReview(tester, draft);
      expect(find.textContaining('Breakfast remains unfilled'), findsNothing);
      expect(find.byType(AiNoticeBox), findsOneWidget);
      expect(find.text('AI-generated itinerary'), findsOneWidget);
      expect(
        find.textContaining('No recommendations could be scheduled'),
        findsOneWidget,
      );
      expect(find.text('Try Again'), findsNothing);
      expect(
        tester
            .widget<AppButton>(find.widgetWithText(AppButton, 'Save'))
            .isDisabled,
        isTrue,
      );
    },
  );
}
