const display = (n) => `${(Math.floor(n / 60) % 12) || 12}:${String(n % 60).padStart(2, '0')} ${n < 720 ? 'AM' : 'PM'}`;
const unique = (values) => [...new Set(values.filter(Boolean))];
const warningMessages = {
  opening_hours_unknown_for_date: 'Opening hours for this date are unconfirmed. Confirm before visiting.',
  dietary_suitability_requires_confirmation: 'Dietary suitability is unconfirmed. Confirm suitable meal options directly with the restaurant.',
  allergen_handling_requires_direct_confirmation: 'Allergen handling is unknown. This restaurant is not confirmed allergy-safe; contact it directly before eating.',
  confirm_current_menu_and_service: 'Confirm the current menu and meal service directly with the restaurant.',
  routing_unknown_planning_buffer_used: 'Travel time could not be verified. The schedule uses an estimated transfer allowance.',
  rest_allowance_unmet: 'The planned rest allowance could not be reserved. Review this day’s schedule.',
  existing_schedule_unknown: 'Some existing entry times or locations are uncertain. Review nearby travel and timing.',
  accepted_candidate_new_evidence_requires_review: 'Additional evidence conflicts with this recommendation. Confirm its suitability before saving or visiting.',
  invalid_existing_entry_times: 'An existing entry has invalid times. Review this day’s schedule.',
  unplaced_existing_entry: 'An existing entry could not be assigned to a time. Review existing plans.',
  unknown_existing_category: 'An existing entry has an unknown category; its meal or activity coverage is uncertain.',
  accommodation_interval_blocks_planning: 'An accommodation entry blocks scheduling time. Review its check-in and check-out times.',
  ambiguous_existing_meal: 'An existing restaurant entry may cover a meal. Confirm the meal and timing.',
  meal_unresolved: 'A meal window has insufficient free time around existing entries.',
};
const warningText = (warning) => warningMessages[warning.code] ?? 'Some schedule information requires organizer review.';
function requirementMessage(requirement) {
  const label = requirement.type === 'activity' ? 'An activity' : `${requirement.type[0].toUpperCase()}${requirement.type.slice(1)}`;
  const descriptions = {
    backend_ineligible: 'Some candidates did not meet backend eligibility rules.',
    documented_incompatibility: 'Some candidates have documented suitability or closure conflicts.',
    unintended_duplicate_visit: 'Previously planned venues cannot fill this slot without an intentional repeat.',
    meal_type_not_supported: 'Available candidates did not support this meal assignment.',
    insufficient_travel_from_predecessor: 'Travel from the preceding stop could not fit.',
    insufficient_travel_to_successor: 'Travel to the following stop could not fit.',
    rest_allowance_unmet: 'The required rest allowance could not be reserved.',
    ranked_pool_exhausted: 'No suitable unused ranked candidate was available.',
    execution_deadline: 'The request execution deadline was reached.',
    placement_attempt_ceiling: 'The bounded scheduling attempt limit was reached.',
    'replacement:request_wide_round_limit': 'The two additional discovery rounds for this request were used.',
    'replacement:provider_discovery_budget_unavailable': 'Further discovery was unavailable because a provider stopped or its request allowance was exhausted.',
    'replacement:execution_deadline': 'Insufficient execution time remained for further discovery.',
    'replacement:replacement_discovery_failed': 'Additional discovery failed.',
    'replacement:replacement_unavailable': 'Candidate replacement was unavailable.',
  };
  const details = unique(requirement.reasons.map((code) => descriptions[code])).slice(0, 3);
  const capacity = requirement.feasible
    ? 'Estimated free time does not guarantee a feasible visit.'
    : 'No feasible scheduling capacity was found under the current timing, rest, and travel rules.';
  return `${label} remains unfilled: ${details.length ? details.join(' ') : 'No suitable candidate could be scheduled.'} ${capacity}`;
}
function reasonFor(candidate, entry, ranking) {
  const parts = ['TomTom identifies this venue near the trip destination.'];
  const matches = candidate.activityMatches?.filter((match) => match.count > 0) ?? [];
  if (entry.kind !== 'restaurant' && matches.length) parts.push(`Matches group interests: ${unique(matches.map((match) => match.value)).join(', ')}.`);
  if (entry.mealType) parts.push(`Selected for the ${entry.mealType} window; current meal service requires confirmation.`);
  if (ranking?.reasonCodes?.includes('dietary_options_reported')) parts.push('Research reports dietary options; suitability still requires direct confirmation.');
  return parts.join(' ');
}

// Only the review/save contract leaves the backend: no preference profiles,
// research excerpts, existing-entry identifiers, or private itinerary notes.
export function serializeDraft(context, result, runtime) {
  const suggestions = result.acceptedEntries.map((entry) => {
    const candidate = result.pool.find((item) => item.id === entry.candidateId);
    const ranking = [...result.rankings.restaurants, ...result.rankings.activities].find((item) => item.candidateId === entry.candidateId);
    return {
      id: entry.id, day_number: entry.dayNumber, category: entry.category,
      title: entry.title, location: entry.location,
      start_time: display(entry.startMinute), end_time: display(entry.endMinute),
      latitude: entry.latitude, longitude: entry.longitude, provider_place_id: entry.providerPlaceId,
      meal_type: entry.mealType, provisional: entry.provisional,
      opening_hours_status: entry.openingHoursStatus,
      reason: reasonFor(candidate, entry, ranking), warnings: unique(entry.warnings.map(warningText)),
      source_urls: unique(candidate.sources.filter((source) => source.url && (ranking?.sourceIds ?? []).includes(source.id)).map((source) => source.url)).slice(0, 3),
    };
  });
  const days = result.dayPlans.map((day) => {
    const entries = suggestions.filter((entry) => entry.day_number === day.dayNumber);
    const unresolved = result.remainingRequirements.filter((requirement) => requirement.dayNumber === day.dayNumber);
    return {
      day_number: day.dayNumber, date: day.date,
      warnings: unique([...day.warnings, ...result.warnings.filter((warning) => warning.dayNumber === day.dayNumber && !warning.candidateId)].map(warningText)),
      unresolved_requirements: unresolved.map((requirement) => ({ id: requirement.requirementId, type: requirement.type,
        feasible_estimate: requirement.feasible, reasons: requirement.reasons, message: requirementMessage(requirement) })),
      activity_target: { range: day.activityTarget.fullDayRange, adjusted: day.activityTarget.adjustedTarget, existing: day.activityTarget.existingCount },
      meals: day.meals.map((meal) => ({ type: meal.type, status: entries.some((entry) => entry.meal_type === meal.type) ? 'scheduled' : meal.status === 'planned' ? 'unresolved' : meal.status })),
    };
  });
  const warnings = [];
  if (context.missingPreferences) warnings.push('Some participants do not have saved preferences.');
  if (runtime.limitations.length) warnings.push('Some provider information was unavailable or request limits were reached. Review the affected recommendations and unfilled requirements.');
  if (!result.pool.some((candidate) => candidate.sources.some((source) => source.url))) warnings.push('Web research was unavailable or yielded no usable evidence. Recommendations require confirmation.');
  return { schema_version: 2, suggestions, days, warnings,
    partial: result.remainingRequirements.length > 0,
    research_mode: result.pool.some((candidate) => candidate.sources.some((source) => source.url)) ? 'web' : 'fallback',
    usage: { ...runtime.usage }, replacement_rounds: result.replacement.roundsUsed,
  };
}
