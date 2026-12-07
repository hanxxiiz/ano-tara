import { buildDayPlans } from './day-planning.mjs';
import { discoverCandidatePool } from './candidates.mjs';
import { rankCandidates } from './candidate-ranking.mjs';

// Shared preparation for initial discovery and replacement. The caller supplies
// authorized, quota-checked context and the request-wide options.runtime.
export async function prepareRankedCandidates(context, input, config, options = {}) {
  if (!Number.isInteger(options.discoveryRound ?? 0) || (options.discoveryRound ?? 0) < 0 || options.discoveryRound > 2) throw new Error('Invalid discovery round');
  // Trusted internal residual plans only; these options are not public request fields.
  const dayPlans = options.dayPlans ?? buildDayPlans(context, input, options.dayPlanning);
  const discovery = await discoverCandidatePool(context, dayPlans, config, options);
  const rankings = await rankCandidates(context, discovery, config);
  return { dayPlans, pool: discovery.pool, rankings, unresolved: discovery.unresolved, limitations: discovery.limitations, usage: { ...discovery.usage } };
}
