import { prepareRankedCandidates } from './candidate-workflow.mjs';
import { constructSchedule } from './scheduling.mjs';
import { evaluateRestaurant } from './candidates.mjs';

const norm = (value) => String(value ?? '').toLowerCase().trim().replace(/\s+/g, ' ');
const unique = (items) => [...new Map(items.map((item) => [JSON.stringify(item), item])).values()];
function mergeIntervals(intervals) {
  const result = [];
  for (const interval of [...intervals].sort((a, b) => a.start - b.start || a.end - b.end)) {
    const last = result.at(-1);
    if (last && interval.start <= last.end) last.end = Math.max(last.end, interval.end);
    else result.push({ start: interval.start, end: interval.end });
  }
  return result;
}

function residualPlans(prepared, schedule) {
  return prepared.dayPlans.flatMap((original) => {
    const needs = schedule.remainingFeasibleRequirements.filter((requirement) => requirement.dayNumber === original.dayNumber);
    if (!needs.length) return [];
    const day = structuredClone(original);
    day.availableIntervals = mergeIntervals(needs.flatMap((requirement) => requirement.availableIntervals));
    day.capacity.availableMinutes = day.availableIntervals.reduce((sum, interval) => sum + interval.end - interval.start, 0);
    day.capacity.estimatedRestMinutes = 0; // Already reserved; discovery only.
    day.activityTarget.remainingCount = needs.filter((requirement) => requirement.type === 'activity').length;
    day.meals = day.meals.map((meal) => {
      const need = needs.find((requirement) => requirement.type === meal.type);
      return { ...meal, status: need ? 'planned' : 'not_applicable', candidateIntervals: need ? need.availableIntervals : [] };
    });
    return [day];
  });
}

function samePlace(a, b) {
  if (a.providerPlaceIds.some((id) => b.providerPlaceIds.includes(id))) return true;
  const lat = (a.position.lat - b.position.lat) * 111320;
  const lon = (a.position.lon - b.position.lon) * 111320 * Math.cos(a.position.lat * Math.PI / 180);
  return norm(a.name) === norm(b.name) && norm(a.address) && norm(a.address) === norm(b.address) && Math.hypot(lat, lon) <= 10;
}

function combineCandidate(old, incoming, groupProfile) {
  const merged = structuredClone(old);
  merged.providerPlaceIds = [...new Set([...old.providerPlaceIds, ...incoming.providerPlaceIds])].sort();
  merged.sources = [...new Map([...old.sources, ...incoming.sources].map((source) => [source.id, structuredClone(source)])).values()];
  merged.evidence = [...new Map([...old.evidence, ...incoming.evidence].map((claim) => [claim.id, structuredClone(claim)])).values()];
  merged.availableReasonCodes = [...new Set([...old.availableReasonCodes, ...incoming.availableReasonCodes])];
  merged.mealSuitability = [...old.mealSuitability, ...incoming.mealSuitability.filter((meal) => !old.mealSuitability.some((prior) => prior.type === meal.type))];
  const identityConflict = norm(old.name) !== norm(incoming.name) || Math.hypot((old.position.lat - incoming.position.lat) * 111320, (old.position.lon - incoming.position.lon) * 111320) > 100 || old.kind !== incoming.kind;
  const reviewed = merged.kind === 'restaurant' ? evaluateRestaurant(merged, groupProfile) : merged.suitability;
  merged.suitability = { ...reviewed,
    eligible: old.suitability.eligible && incoming.suitability.eligible && reviewed.eligible && !identityConflict,
    rejectionReasons: [...new Set([...old.suitability.rejectionReasons, ...incoming.suitability.rejectionReasons, ...reviewed.rejectionReasons, ...(identityConflict ? ['replacement_identity_conflict'] : [])])],
  };
  return merged;
}

function mergeDiscovery(prepared, incoming, schedule, context, runtime) {
  let pool = structuredClone(prepared.pool);
  const mapping = new Map(), fresh = new Set();
  for (const candidate of incoming.pool) {
    const index = pool.findIndex((old) => samePlace(old, candidate));
    if (index >= 0) {
      mapping.set(candidate.id, pool[index].id);
      fresh.add(pool[index].id);
      pool[index] = combineCandidate(pool[index], candidate, context.groupProfile);
    } else {
      pool.push(structuredClone(candidate)); mapping.set(candidate.id, candidate.id); fresh.add(candidate.id);
    }
  }
  const accepted = new Set(schedule.acceptedEntries.map((entry) => entry.candidateId));
  const priority = (candidate) => accepted.has(candidate.id) ? 0 : fresh.has(candidate.id) && candidate.suitability.eligible ? 1 : candidate.suitability.eligible ? 2 : 3;
  pool = pool.map((candidate, index) => ({ candidate, index })).sort((a, b) => priority(a.candidate) - priority(b.candidate) || a.index - b.index)
    .slice(0, runtime.limits.maxCandidates).map(({ candidate }) => candidate);
  const retained = new Set(pool.map((candidate) => candidate.id));
  const rankings = { mode: 'merged_replacement', restaurants: [], activities: [], alternatives: { restaurants: [], activities: [] } };
  for (const key of ['restaurants', 'activities']) {
    const rows = new Map((prepared.rankings[key] ?? []).map((row) => [row.candidateId, structuredClone(row)]));
    for (const row of incoming.rankings[key] ?? []) {
      const id = mapping.get(row.candidateId);
      rows.set(id, { ...structuredClone(row), candidateId: id });
    }
    rankings[key] = [...rows.values()].filter((row) => retained.has(row.candidateId));
    const selected = new Set(rankings[key].map((row) => row.candidateId));
    rankings.alternatives[key] = [...new Set([...(prepared.rankings.alternatives?.[key] ?? []), ...(incoming.rankings.alternatives?.[key] ?? []).map((id) => mapping.get(id))])]
      .filter((id) => retained.has(id) && !selected.has(id));
  }
  return { ...prepared, pool, rankings, usage: { ...runtime.usage }, limitations: unique([...(prepared.limitations ?? []), ...incoming.limitations]) };
}

function discoveryPossible(plans, config, runtime) {
  const meals = plans.some((day) => day.meals.some((meal) => meal.status === 'planned'));
  const activities = plans.some((day) => day.activityTarget.remainingCount > 0);
  if (!config.tomtomKey) return false; // A research-only venue cannot be grounded.
  const direct = (meals && runtime.canRequest('tomtomRestaurant')) || (activities && runtime.canRequest('tomtomActivity'));
  const research = config.tavilyKey && runtime.canRequest('tomtomIdentity') && ((meals && runtime.canRequest('tavilyRestaurant')) || (activities && runtime.canRequest('tavilyActivity')));
  return Boolean(direct || research);
}

/** Internal Phase 5B entry point. No quota RPC or production activation. */
export async function replaceCandidates(context, prepared, initialSchedule, config, { runtime, maxAdditionalRounds = 2, schedulingOptions = {} } = {}) {
  if (!runtime?.canRequest || !runtime?.replacementState) throw new Error('Shared candidate runtime is required');
  if (!Number.isInteger(maxAdditionalRounds) || maxAdditionalRounds < 0 || maxAdditionalRounds > 2) throw new Error('Replacement rounds must be between zero and two');
  for (const source of [prepared, initialSchedule]) for (const [bucket, used] of Object.entries(source.usage ?? {})) if ((runtime.usage[bucket] ?? 0) < used) throw new Error('Replacement must preserve request-wide runtime usage');
  const state = runtime.replacementState;
  if (state.running) throw new Error('Replacement is already running for this request');
  state.running = true;
  let current = structuredClone(initialSchedule), working = structuredClone(prepared);
  const startingRound = state.discoveryRounds;
  let skipped = 0, stopReason = 'fulfilled';
  const resume = async () => {
    current = await constructSchedule(context, working, config, { ...schedulingOptions, runtime, previousSchedule: current });
    skipped += current.reusedFailureCount;
  };
  try {
    // Existing candidates always get the first opportunity. The scheduler's
    // failure ledger skips prior failures when their actual conditions match.
    if (current.remainingRequirements.length && runtime.remainingMs() > 0) await resume();
    while (current.remainingRequirements.length) {
      const plans = residualPlans(working, current);
      if (!plans.length) { stopReason = 'no_estimated_feasible_capacity'; break; }
      if (current.remainingRequirements.some((requirement) => requirement.reasons.includes('placement_attempt_ceiling'))) { stopReason = 'scheduling_attempt_ceiling'; break; }
      if (runtime.remainingMs() < runtime.limits.timeoutMs) { stopReason = 'execution_deadline'; break; }
      if (state.discoveryRounds >= maxAdditionalRounds) { stopReason = maxAdditionalRounds === 0 ? 'additional_discovery_disabled' : 'request_wide_round_limit'; break; }
      const acceptedIds = new Set(current.acceptedEntries.map((entry) => entry.candidateId));
      if (working.pool.length >= runtime.limits.maxCandidates && working.pool.every((candidate) => acceptedIds.has(candidate.id))) { stopReason = 'candidate_pool_full_of_accepted_entries'; break; }
      if (!discoveryPossible(plans, config, runtime)) { stopReason = 'provider_discovery_budget_unavailable'; break; }
      const round = ++state.discoveryRounds; // Failed rounds are not refunded.
      try {
        const incoming = await prepareRankedCandidates(context, {}, config, { runtime, dayPlans: plans, discoveryRound: round });
        working = mergeDiscovery(working, incoming, current, context, runtime);
      } catch {
        runtime.note('replacement_discovery_failed');
        stopReason = 'replacement_discovery_failed';
        break;
      }
      await resume(); // Feasibility estimates never bypass actual validation.
    }
    for (const entry of current.acceptedEntries) if (!working.pool.find((candidate) => candidate.id === entry.candidateId)?.suitability.eligible) {
      entry.provisional = true;
      const warning = { code: 'accepted_candidate_new_evidence_requires_review', dayNumber: entry.dayNumber, candidateId: entry.candidateId, requirementId: entry.requirementId };
      entry.warnings = unique([...entry.warnings, warning]); current.warnings = unique([...current.warnings, warning]);
    }
    const remainingRequirements = current.remainingRequirements.map((requirement) => ({ ...requirement, reasons: [...new Set([...requirement.reasons, `replacement:${stopReason}`])] }));
    return { ...current, remainingRequirements, remainingFeasibleRequirements: remainingRequirements.filter((requirement) => requirement.feasible),
      pool: working.pool, rankings: working.rankings, dayPlans: working.dayPlans,
      limitations: unique([...(current.limitations ?? []), ...runtime.limitations]), usage: { ...runtime.usage },
      replacement: { roundsUsed: state.discoveryRounds, roundsThisCall: state.discoveryRounds - startingRound, cachedFailuresSkipped: skipped, stopReason } };
  } finally { state.running = false; }
}
