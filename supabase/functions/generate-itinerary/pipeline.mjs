import { createCandidateRuntime } from './candidate-runtime.mjs';
import { prepareRankedCandidates } from './candidate-workflow.mjs';
import { constructSchedule } from './scheduling.mjs';
import { replaceCandidates } from './replacement.mjs';
import { serializeDraft } from './response.mjs';

// Request-wide ceilings, including replacement. Public input cannot override
// these limits. Other safeguards retain the candidate runtime defaults.
export const GENERATION_LIMITS = Object.freeze({
  tavilyActivity: 4, tavilyRestaurant: 4, tavilySupport: 2,
  tomtomActivity: 9, tomtomRestaurant: 4, tomtomIdentity: 6,
  groq: 3, tomtomRouting: 24,
});

// Called only after server-side authorization and the single generation RPC.
export async function generateDraft(context, input, config, options = {}) {
  const requestLimits = { ...GENERATION_LIMITS, ...options.requestLimits };
  const runtime = options.runtime ?? createCandidateRuntime(requestLimits, { startedAt: options.startedAt });
  const prepared = await prepareRankedCandidates(context, input, config, { runtime });
  const schedule = await constructSchedule(context, prepared, config, { runtime });
  let result;
  try {
    result = await replaceCandidates(context, prepared, schedule, config, { runtime });
  } catch {
    // Preserve the validated initial schedule if a replacement stage fails.
    runtime.note('replacement_unavailable');
    result = { ...schedule, pool: prepared.pool, rankings: prepared.rankings,
      dayPlans: prepared.dayPlans, replacement: { roundsUsed: runtime.replacementState.discoveryRounds, stopReason: 'replacement_unavailable' } };
  }
  return serializeDraft(context, result, runtime);
}
