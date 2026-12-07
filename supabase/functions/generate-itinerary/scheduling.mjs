import { DEFAULT_DAY_PLANNING_CONFIG, parsePlanningTimestamp } from './day-planning.mjs';
import { routeMinutes } from './providers.mjs';

const compare = (a, b) => a < b ? -1 : a > b ? 1 : 0;
const order = (a, b) => a.start - b.start || a.end - b.end || compare(a.ref, b.ref);
const norm = (s) => String(s ?? '').normalize('NFKD').toLowerCase().replace(/\p{M}/gu, '').replace(/[^\p{L}\p{N}]+/gu, ' ').trim();
const validPosition = (p) => Number.isFinite(p?.lat) && Number.isFinite(p?.lon) && Math.abs(p.lat) <= 90 && Math.abs(p.lon) <= 180;
const total = (intervals) => intervals.reduce((sum, { start, end }) => sum + end - start, 0);

function subtract(intervals, blocks) {
  let free = intervals.map(({ start, end }) => ({ start, end }));
  for (const block of blocks) free = free.flatMap(({ start, end }) => block.end <= start || block.start >= end ? [{ start, end }] : [
    ...(block.start > start ? [{ start, end: block.start }] : []), ...(block.end < end ? [{ start: block.end, end }] : []),
  ]);
  return free.sort((a, b) => a.start - b.start);
}
const intersect = (a, b) => a.flatMap((one) => b.map((two) => ({ start: Math.max(one.start, two.start), end: Math.min(one.end, two.end) })).filter(({ start, end }) => start < end));

function existingStops(items) {
  return items.map((item) => {
    const start = parsePlanningTimestamp(item?.starts_at), end = parsePlanningTimestamp(item?.ends_at);
    return { ref: typeof item?.id === 'string' ? `existing:${item.id}` : `existing:${JSON.stringify([item?.starts_at, item?.ends_at, item?.location_name, item?.title])}`,
      start: start === null ? null : start / 60000, end: end === null ? null : end / 60000,
      position: { lat: item?.latitude, lon: item?.longitude }, name: item?.location_name || item?.title || '',
      providerPlaceIds: item?.provider_place_id ? [item.provider_place_id] : [],
    };
  }).sort((a, b) => (a.start ?? Infinity) - (b.start ?? Infinity) || (a.end ?? Infinity) - (b.end ?? Infinity) || compare(a.ref, b.ref));
}

function samePlace(candidate, stop) {
  if (candidate.providerPlaceIds.some((id) => stop.providerPlaceIds.includes(id))) return true;
  if (stop.providerPlaceIds.length) return false; // Grounded distinct branches.
  if (norm(candidate.name) !== norm(stop.name)) return false;
  // Without coordinates, an exact existing name is a possible duplicate. An
  // explicit repeat allowance is needed; do not guess that it is another branch.
  if (!validPosition(stop.position)) return true;
  const lat = (candidate.position.lat - stop.position.lat) * 111320;
  const lon = (candidate.position.lon - stop.position.lon) * 111320 * Math.cos(candidate.position.lat * Math.PI / 180);
  return Math.hypot(lat, lon) <= 100;
}

function openingIntervals(candidate, day) {
  const evidence = candidate.evidence.find((claim) => claim.claim === 'reported_opening_hours' && claim.status === 'confirmed' && claim.basis === 'provider');
  const data = evidence?.details;
  const unknown = { status: 'unknown', intervals: [{ start: day.boundaries.start, end: day.boundaries.end }] };
  if (data?.mode !== 'nextSevenDays' || data.timeZone !== 'Asia/Manila' || !Array.isArray(data.ranges) || !data.ranges.length) return unknown;
  const retrieved = Date.parse(evidence.retrievedAt);
  if (!Number.isFinite(retrieved)) return unknown;
  const localToday = new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Manila', year: 'numeric', month: '2-digit', day: '2-digit' }).format(new Date(retrieved));
  const today = Date.parse(`${localToday}T00:00:00+08:00`) / 60000;
  const midnight = Date.parse(`${day.date}T00:00:00+08:00`) / 60000;
  if (midnight < today || midnight >= today + 7 * 1440) return unknown;
  const point = (value) => {
    if (!value || !Number.isInteger(value.hour) || !Number.isInteger(value.minute)) return null;
    return parsePlanningTimestamp(`${value.date}T${String(value.hour).padStart(2, '0')}:${String(value.minute).padStart(2, '0')}:00+08:00`);
  };
  const ranges = [];
  for (const range of data.ranges) {
    const start = point(range.start), end = point(range.end);
    if (start === null || end === null || end <= start) return unknown;
    ranges.push({ start: start / 60000 - midnight, end: end / 60000 - midnight });
  }
  return { status: 'provider_reported', intervals: intersect(ranges, [{ start: day.boundaries.start, end: day.boundaries.end }]) };
}

function reserveRest(day) {
  // Keep meal opportunities intact. Rest has no invented venue or travel origin.
  const mealWindows = day.meals.filter((meal) => meal.status !== 'not_applicable').map((meal) => meal.effectiveWindow ?? meal.window);
  let free = subtract(day.availableIntervals, mealWindows);
  const intervals = [];
  let remaining = day.capacity.estimatedRestMinutes;
  const midpoint = Math.floor((day.boundaries.start + day.boundaries.end) / 2);
  // One contiguous allowance where possible, otherwise whole free fragments.
  while (remaining > 0 && free.length) {
    const fits = free.filter((interval) => interval.end - interval.start >= remaining);
    const choices = fits.length ? fits : free;
    choices.sort((a, b) => Math.abs(Math.max(a.start, Math.min(midpoint, a.end - Math.min(remaining, a.end - a.start))) - midpoint) - Math.abs(Math.max(b.start, Math.min(midpoint, b.end - Math.min(remaining, b.end - b.start))) - midpoint) || a.start - b.start);
    const chosen = choices[0], duration = Math.min(remaining, chosen.end - chosen.start);
    const start = Math.max(chosen.start, Math.min(midpoint, chosen.end - duration));
    const block = { start, end: start + duration };
    intervals.push(block); remaining -= duration; free = subtract(free, [block]);
  }
  return { intervals: intervals.sort((a, b) => a.start - b.start), missingMinutes: remaining };
}

function neighbors(stops, start, end) {
  const before = stops.filter((stop) => stop.end <= start);
  const after = stops.filter((stop) => stop.start >= end);
  const previousEnd = Math.max(-Infinity, ...before.map((stop) => stop.end));
  const nextStart = Math.min(Infinity, ...after.map((stop) => stop.start));
  return { previous: before.filter((stop) => stop.end === previousEnd), next: after.filter((stop) => stop.start === nextStart) };
}

function earliestArrival(from, travel, until, rest) {
  if (travel === 0) return from;
  const segment = subtract([{ start: from, end: until }], rest).find((interval) => interval.end - interval.start >= travel);
  return segment ? segment.start + travel : Infinity;
}

/** Internal Phase 5A API. Reuse the SAME runtime used by Phase 4. */
export async function constructSchedule(context, prepared, config, { runtime, repeatVisits = [], allowRestaurantRepeatsAcrossDays = true, maxPlacementAttempts = 200, previousSchedule = null } = {}) {
  if (!runtime?.request || !runtime?.remainingMs) throw new Error('Shared candidate runtime is required');
  if (!Number.isInteger(maxPlacementAttempts) || maxPlacementAttempts < 1 || maxPlacementAttempts > 1000 || typeof allowRestaurantRepeatsAcrossDays !== 'boolean' || !Array.isArray(repeatVisits)) throw new Error('Invalid scheduling options');
  if (!Array.isArray(prepared.dayPlans) || !Array.isArray(prepared.pool) || !Array.isArray(context.existingItems) || !context.groupProfile) throw new Error('Scheduling context is required');
  for (const [bucket, used] of Object.entries(prepared.usage ?? {})) if ((runtime.usage[bucket] ?? 0) < used) throw new Error('Phase 4 runtime usage must be preserved');
  for (const [bucket, used] of Object.entries(previousSchedule?.usage ?? {})) if ((runtime.usage[bucket] ?? 0) < used) throw new Error('Schedule runtime usage must be preserved');
  const existing = existingStops(context.existingItems);
  const realStops = existing.filter((stop) => stop.start !== null && stop.end !== null && stop.end > stop.start);
  const acceptedEntries = structuredClone(previousSchedule?.acceptedEntries ?? []);
  const rejectedCandidates = structuredClone(previousSchedule?.rejectedCandidates ?? []);
  const warnings = structuredClone(previousSchedule?.warnings ?? []).filter((warning) => warning.code !== 'routing_unknown_planning_buffer_used');
  const remainingRequirements = [];
  const restIntervals = [], states = [];
  const pool = new Map(prepared.pool.map((candidate) => [candidate.id, candidate]));
  const filled = new Set();
  for (const entry of acceptedEntries) {
    const candidate = pool.get(entry.candidateId);
    if (!candidate || filled.has(entry.requirementId) || !prepared.dayPlans.some((day) => day.dayNumber === entry.dayNumber)) throw new Error('Accepted schedule cannot be resumed with this pool');
    filled.add(entry.requirementId);
    entry.warnings = entry.warnings.filter((warning) => warning.code !== 'routing_unknown_planning_buffer_used');
    realStops.push({ ref: entry.id, start: Date.parse(entry.starts_at) / 60000, end: Date.parse(entry.ends_at) / 60000, position: { lat: entry.latitude, lon: entry.longitude }, name: entry.title, providerPlaceIds: candidate.providerPlaceIds, generated: true, entry });
  }
  realStops.sort(order);
  runtime.schedulingFailures ??= new Map();
  const legCache = new Map();
  let attempts = 0, reusedFailureCount = 0;
  const warn = (code, dayNumber, candidateId = null, requirementId = null) => {
    const warning = { code, dayNumber, candidateId, requirementId };
    if (!warnings.some((item) => JSON.stringify(item) === JSON.stringify(warning))) warnings.push(warning);
    return warning;
  };
  for (const day of [...prepared.dayPlans].sort((a, b) => a.dayNumber - b.dayNumber)) {
    const midnight = Date.parse(`${day.date}T00:00:00+08:00`) / 60000;
    const buffer = day.capacity.defaultTravelBufferMinutes ?? DEFAULT_DAY_PLANNING_CONFIG.paces[day.pace ?? 'balanced'].travelBufferMinutes;
    if (!Number.isFinite(midnight) || !Number.isInteger(buffer) || buffer < 0) throw new Error('Invalid day scheduling assumptions');
    const previousRest = previousSchedule?.restAllowances?.find((allowance) => allowance.dayNumber === day.dayNumber);
    const rest = previousRest ? { intervals: previousSchedule.restIntervals.filter((interval) => interval.dayNumber === day.dayNumber).map(({ start, end }) => ({ start, end })), missingMinutes: previousRest.missingMinutes } : reserveRest(day);
    const state = { day, midnight, buffer, rest, requirements: [] };
    states.push(state);
    restIntervals.push(...rest.intervals.map((interval) => ({ dayNumber: day.dayNumber, ...interval })));
    if (rest.missingMinutes) warn('rest_allowance_unmet', day.dayNumber);
    if (day.capacity.uncertain) warn('existing_schedule_unknown', day.dayNumber);
  }
  const globalRest = states.flatMap((state) => state.rest.intervals.map(({ start, end }) => ({ start: state.midnight + start, end: state.midnight + end })));

  async function leg(from, to, buffer) {
    const key = validPosition(from.position) && validPosition(to.position) ? `${from.position.lat},${from.position.lon}:${to.position.lat},${to.position.lon}` : `${from.ref}:${to.ref}`;
    if (!legCache.has(key)) {
      let minutes = null;
      if (config.tomtomKey && validPosition(from.position) && validPosition(to.position)) {
        try { minutes = await routeMinutes(config, from.position, to.position, runtime); } catch { /* Unknown routes stay explicit. */ }
      }
      legCache.set(key, minutes);
    }
    const minutes = legCache.get(key);
    return { fromRef: from.ref, toRef: to.ref, minutes: minutes ?? buffer, status: minutes === null ? 'unknown' : 'provider_reported', basis: minutes === null ? 'planning_buffer' : 'tomtom_route_summary' };
  }

  function freeFor(state) {
    return subtract(state.day.availableIntervals, [
      ...state.rest.intervals,
      ...acceptedEntries.filter((entry) => entry.dayNumber === state.day.dayNumber).map((entry) => ({ start: entry.startMinute, end: entry.endMinute })),
    ]);
  }

  function choices(kind) {
    const key = kind === 'restaurant' ? 'restaurants' : 'activities';
    const ranked = prepared.rankings?.[key] ?? [];
    const rows = new Map(ranked.map((row) => [row.candidateId, row]));
    return [...new Set([...ranked.map((row) => row.candidateId), ...(prepared.rankings?.alternatives?.[key] ?? [])])].map((id) => ({ candidate: pool.get(id), ranking: rows.get(id), id }));
  }

  function duplicate(candidate, state, requirement) {
    const prior = [...existing, ...realStops.filter((stop) => stop.generated)].filter((stop) => samePlace(candidate, stop));
    if (!prior.length) return { blocked: false, intentional: false };
    const explicit = repeatVisits.some((rule) => candidate.providerPlaceIds.includes(rule.providerPlaceId) && rule.dayNumber === state.day.dayNumber && (requirement.type === 'activity' ? rule.type === 'activity' : rule.mealType === requirement.type));
    const otherDay = prior.every((stop) => stop.start !== null && new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Manila', year: 'numeric', month: '2-digit', day: '2-digit' }).format(new Date(stop.start * 60000)) !== state.day.date);
    const permitted = explicit || (candidate.kind === 'restaurant' && allowRestaurantRepeatsAcrossDays && otherDay);
    return { blocked: !permitted, intentional: permitted };
  }

  async function failureKey(candidate, ranking, id, state, requirement) {
    const evidence = (candidate?.evidence ?? []).filter((claim) => claim.claim === 'reported_opening_hours' || claim.status === 'contradicted')
      .map((claim) => JSON.stringify([claim.claim, claim.status, claim.basis, claim.requirementProfileId, claim.claim === 'reported_opening_hours' ? [claim.details, claim.retrievedAt] : null]));
    const signature = JSON.stringify([id, { type: requirement.type, duration: requirement.duration, window: requirement.window }, state.day.date, freeFor(state), globalRest, state.buffer,
      realStops.map((stop) => [stop.ref, stop.start, stop.end, stop.position, stop.providerPlaceIds]),
      existing.map((stop) => [stop.name, stop.start, stop.position, stop.providerPlaceIds]),
      candidate?.kind, candidate?.name, candidate?.position, candidate?.providerPlaceIds,
      candidate?.suitability?.eligible, candidate?.estimatedVisitDuration, candidate?.mealSuitability,
      [...new Set(evidence)].sort(), ranking?.estimatedDurationMinutes, ranking?.mealTypes,
      repeatVisits, allowRestaurantRepeatsAcrossDays, Boolean(config.tomtomKey)]);
    const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(signature));
    return Array.from(new Uint8Array(digest), (byte) => byte.toString(16).padStart(2, '0')).join('');
  }

  async function placeRequirement(state, requirement) {
    const kind = requirement.type === 'activity' ? 'attraction' : 'restaurant';
    const failures = [];
    for (const { candidate, ranking, id } of choices(kind)) {
      if (runtime.remainingMs() <= 0 || attempts >= maxPlacementAttempts) break;
      const key = await failureKey(candidate, ranking, id, state, requirement);
      const cached = previousSchedule && runtime.schedulingFailures.get(key);
      if (cached) { failures.push(...cached); reusedFailureCount++; continue; }
      const reject = (reasons) => {
        const unique = [...new Set(reasons)];
        rejectedCandidates.push({ dayNumber: state.day.dayNumber, requirementId: requirement.id, candidateId: id, reasons: unique });
        failures.push(...unique);
        if (runtime.remainingMs() > 0 && attempts < maxPlacementAttempts) runtime.schedulingFailures.set(key, unique);
      };
      if (!candidate || candidate.kind !== kind || !candidate.suitability?.eligible || !validPosition(candidate.position) || !Array.isArray(candidate.providerPlaceIds) || !candidate.providerPlaceIds.length) { reject(['backend_ineligible']); continue; }
      if (candidate.evidence.some((claim) => claim.status === 'contradicted' && ['dietary_options_reported', 'allergen_handling', 'combined_dietary_option_reported', 'operating_status'].includes(claim.claim))) { reject(['documented_incompatibility']); continue; }
      const repeated = duplicate(candidate, state, requirement);
      if (repeated.blocked) { reject(['unintended_duplicate_visit']); continue; }
      if (kind === 'restaurant' && (!candidate.mealSuitability.some((meal) => meal.type === requirement.type && meal.status !== 'contradicted') || (ranking && !ranking.mealTypes.includes(requirement.type)))) { reject(['meal_type_not_supported']); continue; }
      const duration = Math.max(requirement.duration, candidate.estimatedVisitDuration?.minutes ?? 0, ranking?.estimatedDurationMinutes ?? 0);
      if (!Number.isInteger(duration) || duration < 15 || duration > 480) { reject(['invalid_duration']); continue; }
      const opening = openingIntervals(candidate, state.day);
      let slots = intersect(freeFor(state), [requirement.window]);
      if (opening.status === 'provider_reported') slots = intersect(slots, opening.intervals);
      const reasons = [];
      for (const slot of slots.sort((a, b) => a.start - b.start || a.end - b.end)) {
        if (slot.end - slot.start < duration) continue;
        if (attempts++ >= maxPlacementAttempts || runtime.remainingMs() <= 0) break;
        let start = slot.start;
        const stop = { ref: `scheduled:${requirement.id}`, position: candidate.position };
        const adjacent = neighbors(realStops, state.midnight + start, state.midnight + start + duration);
        for (const previous of adjacent.previous) {
          const route = await leg(previous, stop, state.buffer);
          const arrival = earliestArrival(previous.end, route.minutes, state.midnight + slot.end - duration, globalRest);
          start = Math.max(start, Math.ceil(arrival - state.midnight));
        }
        if (start + duration > slot.end) { reasons.push('insufficient_travel_from_predecessor'); continue; }
        let feasible = true;
        for (const next of adjacent.next) {
          const route = await leg(stop, next, state.buffer);
          if (earliestArrival(state.midnight + start + duration, route.minutes, next.start, globalRest) > next.start) { feasible = false; reasons.push('insufficient_travel_to_successor'); }
        }
        if (!feasible) continue;
        if (runtime.remainingMs() <= 0) break;
        const end = start + duration;
        if (realStops.some((entry) => state.midnight + start < entry.end && state.midnight + end > entry.start)) { reasons.push('existing_or_accepted_overlap'); continue; }
        const entryWarnings = [];
        if (opening.status === 'unknown') entryWarnings.push(warn('opening_hours_unknown_for_date', state.day.dayNumber, id, requirement.id));
        if (kind === 'restaurant') {
          if (!candidate.suitability.profileResults?.length || candidate.suitability.profileResults.some((profile) => profile.status !== 'confirmed') || context.groupProfile.preferenceCoverage.missingPreferenceRows) entryWarnings.push(warn('dietary_suitability_requires_confirmation', state.day.dayNumber, id, requirement.id));
          if (context.groupProfile.preferenceCoverage.missingPreferenceRows || context.groupProfile.requirementProfiles.some((profile) => profile.allergies.length)) entryWarnings.push(warn('allergen_handling_requires_direct_confirmation', state.day.dayNumber, id, requirement.id));
          entryWarnings.push(warn('confirm_current_menu_and_service', state.day.dayNumber, id, requirement.id));
        }
        const accepted = { id: stop.ref, requirementId: requirement.id, candidateId: id, providerPlaceId: candidate.providerPlaceId,
          kind, mealType: kind === 'restaurant' ? requirement.type : null, dayNumber: state.day.dayNumber, date: state.day.date,
          startMinute: start, endMinute: end, starts_at: new Date((state.midnight + start) * 60000).toISOString(), ends_at: new Date((state.midnight + end) * 60000).toISOString(),
          title: candidate.name, location: candidate.address, category: candidate.appCategory, latitude: candidate.position.lat, longitude: candidate.position.lon,
          duration: { minutes: duration, basis: 'planning_estimate', verified: false }, openingHoursStatus: opening.status,
          intentionalRepeat: repeated.intentional, provisional: candidate.suitability.provisional || entryWarnings.length > 0 || state.day.capacity.uncertain || state.rest.missingMinutes > 0, warnings: entryWarnings,
        };
        acceptedEntries.push(accepted);
        realStops.push({ ...stop, start: state.midnight + start, end: state.midnight + end, name: candidate.name, providerPlaceIds: candidate.providerPlaceIds, generated: true, entry: accepted });
        realStops.sort(order);
        return { accepted: true };
      }
      reject(reasons.length ? reasons : [opening.status === 'provider_reported' ? 'outside_reported_opening_hours_or_no_capacity' : 'insufficient_contiguous_capacity']);
    }
    if (runtime.remainingMs() <= 0) failures.push('execution_deadline');
    if (attempts >= maxPlacementAttempts) failures.push('placement_attempt_ceiling');
    return { accepted: false, reasons: [...new Set(failures.length ? failures : ['ranked_pool_exhausted'])] };
  }

  for (const state of states) {
    // Meals first, then earliest-fit activities. Never move accepted entries or
    // reopen previous selections; additional discovery/replacement is Phase 5B.
    for (const meal of state.day.meals.filter((meal) => !['covered_existing', 'not_applicable'].includes(meal.status))) {
      const requirement = { id: `day-${state.day.dayNumber}:${meal.type}`, type: meal.type, duration: meal.estimatedDuration, window: meal.effectiveWindow ?? meal.window };
      if (filled.has(requirement.id)) continue;
      const result = await placeRequirement(state, requirement);
      if (!result.accepted) state.requirements.push({ ...requirement, reasons: result.reasons });
    }
    for (let index = 0; index < state.day.activityTarget.remainingCount; index++) {
      const requirement = { id: `day-${state.day.dayNumber}:activity-${index + 1}`, type: 'activity', duration: state.day.capacity.defaultActivityDuration, window: state.day.boundaries };
      if (filled.has(requirement.id)) continue;
      const result = state.rest.missingMinutes ? { accepted: false, reasons: ['rest_allowance_unmet'] } : await placeRequirement(state, requirement);
      if (!result.accepted) state.requirements.push({ ...requirement, reasons: result.reasons });
    }
    let feasibilityFree = freeFor(state);
    for (const requirement of state.requirements) {
      const availableIntervals = intersect(feasibilityFree, [requirement.window]);
      // Feasibility for an as-yet-unknown venue is a planning estimate. Routing
      // and visit-specific hours/durations must be rechecked in Phase 5B.
      const opportunity = !(requirement.type === 'activity' && state.rest.missingMinutes > 0) && availableIntervals.find((interval) => {
        const next = neighbors(realStops, state.midnight + interval.start, state.midnight + interval.end);
        return interval.end - interval.start >= requirement.duration + (next.previous.length ? state.buffer : 0) + (next.next.length ? state.buffer : 0);
      });
      if (opportunity) {
        const next = neighbors(realStops, state.midnight + opportunity.start, state.midnight + opportunity.end);
        const padding = next.previous.length ? state.buffer : 0;
        // Scratch accounting only, never an accepted entry or final slot. Leave
        // an estimated transfer allowance between hypothetical new stops.
        feasibilityFree = subtract(feasibilityFree, [{ start: opportunity.start, end: Math.min(opportunity.end, opportunity.start + padding + requirement.duration + state.buffer) }]);
      }
      remainingRequirements.push({ dayNumber: state.day.dayNumber, requirementId: requirement.id, type: requirement.type, estimatedDuration: requirement.duration, window: { start: requirement.window.start, end: requirement.window.end }, availableIntervals, feasible: Boolean(opportunity), feasibilityBasis: 'planning_estimate', reasons: requirement.reasons });
    }
  }
  // Rebuild actual final adjacency, so warnings/legs never refer to a direct leg
  // that was subsequently replaced by insertion of an intervening activity.
  const travelLegs = [], seenLegs = new Set();
  for (const stop of realStops.filter((item) => item.generated)) {
    const state = states.find((item) => item.day.dayNumber === stop.entry.dayNumber);
    const adjacent = neighbors(realStops.filter((item) => item !== stop), stop.start, stop.end);
    for (const [from, to] of [...adjacent.previous.map((previous) => [previous, stop]), ...adjacent.next.map((next) => [stop, next])]) {
      const key = `${from.ref}:${to.ref}`;
      if (seenLegs.has(key)) continue;
      seenLegs.add(key);
      const route = await leg(from, to, state.buffer);
      travelLegs.push(route);
      if (route.status === 'unknown') for (const endpoint of [from, to].filter((item) => item.generated)) {
        const warning = warn('routing_unknown_planning_buffer_used', endpoint.entry.dayNumber, endpoint.entry.candidateId, endpoint.entry.requirementId);
        if (!endpoint.entry.warnings.some((item) => item.code === warning.code)) endpoint.entry.warnings.push(warning);
        endpoint.entry.provisional = true;
      }
    }
  }
  acceptedEntries.sort((a, b) => a.dayNumber - b.dayNumber || a.startMinute - b.startMinute || compare(a.id, b.id));
  const limitations = [...(prepared.limitations ?? []), ...runtime.limitations].filter((item, index, all) => all.findIndex((other) => JSON.stringify(other) === JSON.stringify(item)) === index);
  return { acceptedEntries, rejectedCandidates, remainingRequirements, remainingFeasibleRequirements: remainingRequirements.filter((requirement) => requirement.feasible),
    restIntervals, restAllowances: states.map((state) => ({ dayNumber: state.day.dayNumber, requiredMinutes: state.day.capacity.estimatedRestMinutes, reservedMinutes: total(state.rest.intervals), missingMinutes: state.rest.missingMinutes })),
    travelLegs, warnings, priorUnresolved: structuredClone(previousSchedule?.priorUnresolved ?? prepared.unresolved ?? []), limitations, usage: { ...runtime.usage }, reusedFailureCount };
}
