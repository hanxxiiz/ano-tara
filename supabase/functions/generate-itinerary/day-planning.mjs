// Server-only capacity estimates. This module performs no provider calls and
// does not construct a final itinerary or change the production pipeline.
const DAY_MS = 86400000;
const TYPES = ['breakfast', 'lunch', 'dinner'];
const compare = (a, b) => a < b ? -1 : a > b ? 1 : 0;
const text = (value) => typeof value === 'string' ? value.trim().toLowerCase().replace(/\s+/g, ' ') : '';
const sumMinutes = (intervals) => intervals.reduce((sum, { start, end }) => sum + end - start, 0);
const localDate = (instant) => new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Manila', year: 'numeric', month: '2-digit', day: '2-digit' }).format(new Date(instant));

function freeze(value) {
  for (const child of Object.values(value)) if (child && typeof child === 'object') freeze(child);
  return Object.freeze(value);
}

// All times are local minutes since midnight, all durations are minutes.
export const DEFAULT_DAY_PLANNING_CONFIG = freeze({
  paces: {
    relaxed: { start: 480, end: 1140, activityRange: [2, 3], activityMinutes: 90, mealMinutes: 60, travelBufferMinutes: 30, restMinutes: 60 },
    balanced: { start: 420, end: 1200, activityRange: [3, 5], activityMinutes: 60, mealMinutes: 60, travelBufferMinutes: 25, restMinutes: 45 },
    packed: { start: 420, end: 1260, activityRange: [5, 7], activityMinutes: 45, mealMinutes: 45, travelBufferMinutes: 20, restMinutes: 30 },
  },
  mealWindows: { breakfast: { start: 420, end: 540 }, lunch: { start: 690, end: 810 }, dinner: { start: 1050, end: 1200 } },
  minimumMealCoverageMinutes: 15,
});

function calendarDate(value) {
  if (typeof value !== 'string' || !/^\d{4}-\d\d-\d\d$/.test(value)) return null;
  const instant = Date.parse(`${value}T00:00:00Z`);
  return Number.isFinite(instant) && new Date(instant).toISOString().slice(0, 10) === value ? value : null;
}

function timestamp(value) {
  // Reject host-local interpretations and JS's rollover of invalid dates.
  if (typeof value !== 'string' || !/^\d{4}-\d\d-\d\dT(?:[01]\d|2[0-3]):[0-5]\d(?::[0-5]\d(?:\.\d{1,6})?)?(?:Z|[+-](?:[01]\d|2[0-3]):[0-5]\d)$/i.test(value) || !calendarDate(value.slice(0, 10))) return null;
  const parsed = Date.parse(value);
  return Number.isFinite(parsed) ? parsed : null;
}

function tripDate(value) {
  const date = calendarDate(value);
  if (date) return date;
  const instant = timestamp(value);
  return instant === null ? null : localDate(instant);
}

function planningConfig(overrides = {}) {
  if (!overrides || typeof overrides !== 'object' || Array.isArray(overrides)) throw new Error('Invalid day planning configuration');
  const config = {
    paces: Object.fromEntries(Object.entries(DEFAULT_DAY_PLANNING_CONFIG.paces).map(([pace, defaults]) => [pace, { ...defaults, ...overrides.paces?.[pace] }])),
    mealWindows: Object.fromEntries(TYPES.map((type) => [type, { ...DEFAULT_DAY_PLANNING_CONFIG.mealWindows[type], ...overrides.mealWindows?.[type] }])),
    minimumMealCoverageMinutes: overrides.minimumMealCoverageMinutes ?? DEFAULT_DAY_PLANNING_CONFIG.minimumMealCoverageMinutes,
  };
  const integer = (n, min = 0) => Number.isInteger(n) && n >= min && n <= 1440;
  const interval = ({ start, end }) => integer(start) && integer(end) && start < end;
  for (const settings of Object.values(config.paces)) {
    if (!interval(settings) || !Array.isArray(settings.activityRange) || settings.activityRange.length !== 2 || !settings.activityRange.every((n) => integer(n)) || settings.activityRange[0] > settings.activityRange[1] || !integer(settings.activityMinutes, 1) || !integer(settings.mealMinutes, 1) || !integer(settings.travelBufferMinutes) || !integer(settings.restMinutes)) throw new Error('Invalid day planning configuration');
  }
  const windows = Object.values(config.mealWindows).sort((a, b) => a.start - b.start);
  if (!windows.every(interval) || windows.some((window, i) => i > 0 && window.start < windows[i - 1].end) || !integer(config.minimumMealCoverageMinutes, 1)) throw new Error('Invalid day planning configuration');
  return config;
}

function mergeIntervals(intervals) {
  const merged = [];
  for (const item of [...intervals].sort((a, b) => a.start - b.start || a.end - b.end)) {
    const previous = merged.at(-1);
    if (previous && item.start <= previous.end) {
      previous.end = Math.max(previous.end, item.end);
      previous.existingEntryIds = [...new Set([...previous.existingEntryIds, ...item.existingEntryIds])].sort(compare);
    } else merged.push({ ...item, existingEntryIds: [...item.existingEntryIds] });
  }
  return merged;
}

function subtract(intervals, occupied) {
  let free = intervals.map((interval) => ({ ...interval }));
  for (const block of occupied) {
    free = free.flatMap(({ start, end }) => block.end <= start || block.start >= end ? [{ start, end }] : [
      ...(block.start > start ? [{ start, end: block.start }] : []),
      ...(block.end < end ? [{ start: block.end, end }] : []),
    ]);
  }
  return free;
}

const intersections = (intervals, window) => intervals.map(({ start, end }) => ({ start: Math.max(start, window.start), end: Math.min(end, window.end) })).filter(({ start, end }) => start < end);
const idOf = (entry) => typeof entry.id === 'string' && entry.id ? entry.id : null;

function prepareEntries(items) {
  return items.map((entry) => {
    const row = entry && typeof entry === 'object' ? entry : {};
    const start = timestamp(row.starts_at), end = timestamp(row.ends_at);
    const valid = start !== null && end !== null && end > start;
    const dates = [tripDate(row.starts_at), tripDate(row.ends_at)].filter(Boolean);
    // If an entry has no usable date, it cannot safely be assigned to one day.
    // Keep its uncertainty visible on every requested day, without inventing time.
    return { entry: row, start, end, valid, dates, sortKey: JSON.stringify([idOf(row), row.category ?? '', row.title ?? '', row.description ?? '', row.starts_at ?? '', row.ends_at ?? '']) };
  }).sort((a, b) => (a.start ?? Infinity) - (b.start ?? Infinity) || (a.end ?? Infinity) - (b.end ?? Infinity) || compare(a.sortKey, b.sortKey));
}

function mentionsConfirmedMeal(entry, type) {
  const category = text(entry.category);
  const title = text(entry.title);
  const description = text(entry.description);
  // Organizer-saved AI meal slots retain an explicit planning marker. Unknown
  // menu/allergen evidence does not erase that existing scheduled meal slot.
  if (['food', 'dining'].includes(category) && new RegExp(`(?:^|\\n)planned meal: ${type}\\.`, 'i').test(entry.description ?? '')) return true;
  const content = `${title} ${description}`;
  // Conservative matching only: uncertain/negative arrangements never count.
  if (new RegExp(`\\b(?:no|without)\\s+(?:\\w+\\s+){0,2}${type}\\b|\\b${type}\\s+(?:is\\s+)?(?:not|excluded|optional|unknown|tbd)|\\b(?:not|never)\\s+(?:\\w+\\s+){0,2}${type}\\b`).test(content) || /\?|\b(?:unconfirmed|maybe|possible|whether|cancelled|canceled|optional|tbd|options)\b|\b(?:on request|subject to|no meals)\b/.test(content)) return false;
  if (['food', 'dining'].includes(category) && new RegExp(`\\b${type}\\b`).test(title)) return true;
  // Explicit meal-only titles may exist under a legacy/custom category.
  if (new RegExp(`^${type}(?:$|\\s+(?:at|with|reservation|booking|buffet)\\b)`).test(title)) return true;
  // Accommodation/tours count only when included/provided meals are explicit.
  return new RegExp(`\\b${type}\\s+(?:is\\s+)?(?:included|provided|booked|reserved|arranged)\\b|\\b(?:includes|provides)\\s+${type}\\b`).test(description);
}

function classification(entry) {
  const category = text(entry.category);
  if (['food', 'dining'].includes(category)) return 'meal';
  if (['accommodation', 'place/check-in', 'check-in'].includes(category)) return 'accommodation';
  if (category === 'travel') return 'travel';
  if (TYPES.some((type) => new RegExp(`^${type}(?:$|\\s+(?:at|with|reservation|booking|buffet)\\b)`).test(text(entry.title)))) return 'meal';
  if (['activity', 'sightseeing', 'place'].includes(category)) return 'activity';
  return 'unknown';
}

function planDay(date, dayNumber, entries, pace, settings, config, arrival, departure) {
  const midnight = Date.parse(`${date}T00:00:00+08:00`);
  const localMinutes = (instant) => (instant - midnight) / 60000;
  let start = settings.start, end = settings.end;
  if (arrival !== null) start = Math.min(end, Math.max(start, Math.ceil(localMinutes(arrival))));
  if (departure !== null) end = Math.max(settings.start, Math.min(end, Math.floor(localMinutes(departure))));
  if (end < start) end = start;
  const span = end - start;
  const boundaryAssumptions = ['pace_hours_are_planning_defaults', 'trip_start_end_used_as_calendar_dates'];
  if (arrival === null) boundaryAssumptions.push('arrival_time_unavailable_no_partial_day_inferred');
  if (departure === null) boundaryAssumptions.push('departure_time_unavailable_no_partial_day_inferred');
  const warnings = [];
  const relevant = entries.filter((item) => item.valid ? item.start < midnight + DAY_MS && item.end > midnight : !item.dates.length || item.dates.some((d) => d === date));
  const invalid = relevant.filter((item) => !item.valid);
  for (const { entry, dates } of invalid) warnings.push({ code: dates.length ? 'invalid_existing_entry_times' : 'unplaced_existing_entry', existingEntryId: idOf(entry) });
  const scheduled = relevant.filter((item) => item.valid).map((item) => ({
    ...item, kind: classification(item.entry),
    dayInterval: { start: Math.max(0, Math.floor(localMinutes(item.start))), end: Math.min(1440, Math.ceil(localMinutes(item.end))) },
    startMinute: Math.max(start, Math.floor(localMinutes(item.start))),
    endMinute: Math.min(end, Math.ceil(localMinutes(item.end))),
  }));
  const within = scheduled.filter((item) => item.startMinute < item.endMinute);
  for (const { entry, kind, startMinute, endMinute } of within) {
    if (kind === 'unknown') warnings.push({ code: 'unknown_existing_category', existingEntryId: idOf(entry) });
    if (kind === 'accommodation' && endMinute - startMinute >= 360) warnings.push({ code: 'accommodation_interval_blocks_planning', existingEntryId: idOf(entry) });
  }
  const occupiedIntervals = mergeIntervals(within.map(({ entry, startMinute, endMinute }) => ({ start: startMinute, end: endMinute, existingEntryIds: idOf(entry) ? [idOf(entry)] : [] })));
  const availableIntervals = subtract(span > 0 ? [{ start, end }] : [], occupiedIntervals);
  // Reserve generic buffers only at edges adjacent to existing occupied time.
  // These are planning estimates, never verified route durations.
  const buffered = availableIntervals.map((interval) => ({
    start: interval.start + (interval.start > start ? settings.travelBufferMinutes : 0),
    end: interval.end - (interval.end < end ? settings.travelBufferMinutes : 0),
  })).filter((interval) => interval.start < interval.end);
  const edgeBufferMinutes = sumMinutes(availableIntervals) - sumMinutes(buffered);
  let scratch = buffered;
  const meals = TYPES.map((type) => {
    const window = { ...config.mealWindows[type] };
    const effectiveWindow = { start: Math.max(start, window.start), end: Math.min(end, window.end) };
    const applicable = effectiveWindow.start < effectiveWindow.end;
    const covering = scheduled.filter(({ entry, dayInterval }) => mentionsConfirmedMeal(entry, type) && sumMinutes(intersections([dayInterval], window)) >= config.minimumMealCoverageMinutes);
    const covered = applicable ? covering[0] : null;
    const candidateIntervals = applicable ? intersections(buffered, effectiveWindow) : [];
    const slot = applicable && !covered ? intersections(scratch, effectiveWindow).find((interval) => interval.end - interval.start >= settings.mealMinutes) : null;
    if (slot) scratch = subtract(scratch, [{ start: slot.start, end: slot.start + settings.mealMinutes }]);
    const status = !applicable ? 'not_applicable' : covered ? 'covered_existing' : slot ? 'planned' : 'unresolved';
    const reason = !applicable ? 'outside_planning_boundaries' : covered ? 'explicit_existing_meal_and_compatible_time' : slot ? 'capacity_reserved_restaurant_not_selected' : 'insufficient_contiguous_meal_time';
    if (status === 'unresolved') warnings.push({ code: 'meal_unresolved', mealType: type });
    if (!covered && applicable && scheduled.some(({ entry, kind, dayInterval }) => kind === 'meal' && sumMinutes(intersections([dayInterval], window)) > 0 && !mentionsConfirmedMeal(entry, type))) warnings.push({ code: 'ambiguous_existing_meal', mealType: type });
    return { type, window, effectiveWindow: applicable ? effectiveWindow : null, estimatedDuration: settings.mealMinutes, status, reason, existingEntryId: covered ? idOf(covered.entry) : null, candidateIntervals };
  });
  const mealCount = meals.filter((meal) => meal.status === 'planned').length;
  const availableMinutes = sumMinutes(availableIntervals);
  const afterMeals = sumMinutes(scratch);
  const newMealBuffers = Math.min(afterMeals, mealCount * settings.travelBufferMinutes);
  const estimatedRestMinutes = Math.min(afterMeals - newMealBuffers, Math.round(settings.restMinutes * span / (settings.end - settings.start)));
  const budgetCapacity = Math.floor(Math.max(0, afterMeals - newMealBuffers - estimatedRestMinutes) / (settings.activityMinutes + settings.travelBufferMinutes));
  const fragmentedCapacity = scratch.reduce((sum, interval) => sum + Math.floor((interval.end - interval.start) / settings.activityMinutes), 0);
  const estimatedActivityCapacity = Math.min(budgetCapacity, fragmentedCapacity);
  const existingCount = within.filter((item) => item.kind === 'activity').length;
  const preferredTarget = Math.floor((settings.activityRange[0] + settings.activityRange[1]) / 2);
  const boundaryTarget = Math.round(preferredTarget * span / (settings.end - settings.start));
  const adjustedTarget = Math.max(existingCount, Math.min(boundaryTarget, existingCount + estimatedActivityCapacity));
  const remainingCount = Math.max(0, adjustedTarget - existingCount);
  const reasons = ['meal_activity_counts_are_separate', 'travel_and_rest_are_planning_estimates'];
  if (span < settings.end - settings.start) reasons.push('reduced_by_known_boundaries');
  if (existingCount) reasons.push('existing_activities_count_toward_target');
  if (occupiedIntervals.length) reasons.push('existing_entries_reduce_free_time');
  if (within.some((item) => item.kind === 'activity' && item.endMinute - item.startMinute > settings.activityMinutes)) reasons.push('long_existing_activities_reduce_capacity');
  if (mealCount) reasons.push('new_meal_capacity_reserved');
  if (fragmentedCapacity < budgetCapacity) reasons.push('fragmented_free_time_reduces_capacity');
  if (adjustedTarget < boundaryTarget) reasons.push('insufficient_capacity_for_preferred_target');
  if (existingCount > boundaryTarget) reasons.push('existing_activities_exceed_planning_target');
  if (invalid.length) reasons.push('capacity_uncertain_due_to_existing_entry_times');
  return {
    dayNumber, date, timeZone: 'Asia/Manila', pace,
    boundaries: { start, end, source: arrival !== null || departure !== null ? 'pace_defaults_with_explicit_timing' : 'pace_defaults' },
    boundaryAssumptions,
    occupiedIntervals, availableIntervals,
    activityTarget: { fullDayRange: [...settings.activityRange], preferredTarget, adjustedTarget, existingCount, remainingCount, reasons },
    meals,
    capacity: {
      availableMinutes,
      estimatedMealMinutes: mealCount * settings.mealMinutes,
      estimatedTravelBufferMinutes: edgeBufferMinutes + newMealBuffers + remainingCount * settings.travelBufferMinutes,
      estimatedRestMinutes,
      estimatedActivityCapacity,
      defaultActivityDuration: settings.activityMinutes,
      defaultTravelBufferMinutes: settings.travelBufferMinutes,
      uncertain: invalid.length > 0,
    },
    warnings: warnings.sort((a, b) => compare(JSON.stringify(a), JSON.stringify(b))),
  };
}

// Shared strict parser for scheduling the same database entries in Phase 5A.
export { timestamp as parsePlanningTimestamp };

/**
 * Pure, internal Phase 3 API. options.config overrides planning defaults;
 * options.arrivalAt/departureAt accept explicit offset-bearing timestamps only.
 * Trip starts_at/ends_at define dates, not inferred arrival/departure times.
 */
export function buildDayPlans(context, input = {}, options = {}) {
  const first = tripDate(context.trip?.starts_at), last = tripDate(context.trip?.ends_at);
  const tripStart = timestamp(context.trip?.starts_at), tripEnd = timestamp(context.trip?.ends_at);
  if (!first || !last || last < first || (tripStart !== null && tripEnd !== null && tripEnd < tripStart)) throw new Error('Trip dates are required for day planning');
  const days = Math.round((Date.parse(`${last}T00:00:00Z`) - Date.parse(`${first}T00:00:00Z`)) / DAY_MS) + 1;
  if (days < 1 || days > 14) throw new Error('Trips must be between 1 and 14 days');
  const scope = input.scope ?? 'trip';
  if (!['day', 'trip'].includes(scope)) throw new Error('Invalid generation scope');
  if (scope === 'day' && (!Number.isInteger(input.selected_day) || input.selected_day < 1 || input.selected_day > days)) throw new Error('Invalid selected day');
  const timing = (value) => value == null ? null : timestamp(value);
  const arrival = timing(options.arrivalAt), departure = timing(options.departureAt);
  if ((options.arrivalAt != null && arrival === null) || (options.departureAt != null && departure === null) || (arrival !== null && departure !== null && departure < arrival)) throw new Error('Invalid explicit trip timing');
  if (!Array.isArray(context.existingItems)) throw new Error('Existing entries are required for day planning');
  const config = planningConfig(options.config);
  const pace = Object.hasOwn(config.paces, context.groupProfile?.pace?.chosen) ? context.groupProfile.pace.chosen : 'balanced';
  const entries = prepareEntries(context.existingItems);
  const targets = scope === 'day' ? [input.selected_day] : Array.from({ length: days }, (_, index) => index + 1);
  return targets.map((dayNumber) => {
    const date = new Date(Date.parse(`${first}T00:00:00Z`) + (dayNumber - 1) * DAY_MS).toISOString().slice(0, 10);
    return planDay(date, dayNumber, entries, pace, config.paces[pace], config, arrival, departure);
  });
}
