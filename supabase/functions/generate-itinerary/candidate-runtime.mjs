import { jsonFetch } from './providers.mjs';

// Application safeguards, not verified account quotas. No retries by default.
export const PHASE4_DEFAULT_LIMITS = Object.freeze({
  tavilyActivity: 2, tavilyRestaurant: 2, tavilySupport: 2,
  tomtomActivity: 3, tomtomRestaurant: 2, tomtomIdentity: 6, groq: 1,
  tomtomRouting: 24,
  maxCandidates: 32, maxActivities: 20, maxRestaurants: 12, alternativesMultiplier: 2,
  resultsPerSearch: 8, maxSources: 24, sourceCharacters: 800,
  maxInputCharacters: 24000, maxOutputCharacters: 20000, outputTokens: 3500,
  concurrency: 2, timeoutMs: 8000, deadlineMs: 90000, reserveMs: 3000,
  minProviderIntervalMs: 250, retries: 0, maxResponseBytes: 262144,
  radiusMeters: 40000, includeOpeningHours: true, categorySearchEnabled: true,
});
const BUCKETS = ['tavilyActivity', 'tavilyRestaurant', 'tavilySupport', 'tomtomActivity', 'tomtomRestaurant', 'tomtomIdentity', 'groq', 'tomtomRouting'];

export function phase4Limits(overrides = {}) {
  const limits = { ...PHASE4_DEFAULT_LIMITS, ...overrides };
  for (const name of Object.keys(overrides)) if (!Object.hasOwn(PHASE4_DEFAULT_LIMITS, name)) throw new Error('Unknown Phase 4 limit');
  for (const [name, value] of Object.entries(limits)) {
    if (['includeOpeningHours', 'categorySearchEnabled'].includes(name)) {
      if (typeof value !== 'boolean') throw new Error('Invalid Phase 4 limit');
    } else if (!Number.isSafeInteger(value) || value < 0) throw new Error('Invalid Phase 4 limit');
  }
  if (limits.concurrency < 1 || limits.concurrency > 4 || limits.retries > 1 || limits.timeoutMs < 1 || limits.timeoutMs > 15000 || limits.deadlineMs <= limits.reserveMs || limits.maxResponseBytes < 1 || limits.maxResponseBytes > 1048576 || limits.radiusMeters < 1 || limits.resultsPerSearch < 1 || limits.resultsPerSearch > 100 || limits.alternativesMultiplier < 1 || limits.alternativesMultiplier > 4 || limits.maxInputCharacters < 1000 || limits.maxInputCharacters > 64000 || limits.outputTokens < 1 || limits.outputTokens > 8000 || limits.maxOutputCharacters < 1 || limits.maxOutputCharacters > 64000 || limits.sourceCharacters < 1 || limits.sourceCharacters > 1500 || limits.maxSources > 100 || limits.maxCandidates > 100 || limits.maxActivities > 100 || limits.maxRestaurants > 100 || limits.deadlineMs > 120000 || limits.minProviderIntervalMs > 5000) throw new Error('Invalid Phase 4 limit');
  if (BUCKETS.some((name) => limits[name] > 30)) throw new Error('Invalid Phase 4 limit');
  return limits;
}

export function createCandidateRuntime(overrides = {}, { now = Date.now, startedAt: requestStartedAt } = {}) {
  const limits = phase4Limits(overrides);
  const startedAt = requestStartedAt ?? now();
  const deadline = startedAt + limits.deadlineMs;
  const usage = Object.fromEntries(BUCKETS.map((bucket) => [bucket, 0]));
  const limitations = [];
  const cache = new Map(), blocked = new Set(), nextStart = new Map();
  const queue = [];
  let active = 0;
  const note = (code, provider = null, bucket = null) => {
    if (!limitations.some((item) => item.code === code && item.provider === provider && item.bucket === bucket)) limitations.push({ code, provider, bucket });
  };
  const service = (bucket) => bucket.startsWith('tomtom') ? 'tomtom' : bucket.startsWith('tavily') ? 'tavily' : 'groq';
  const remainingMs = () => Math.max(0, deadline - now() - limits.reserveMs);
  const canRequest = (bucket) => BUCKETS.includes(bucket) && usage[bucket] < limits[bucket] && !blocked.has(service(bucket)) && remainingMs() > 0;
  async function slot(work) {
    if (active >= limits.concurrency) await new Promise((resolve) => queue.push(resolve));
    active++;
    try { return await work(); }
    finally { active--; queue.shift()?.(); }
  }
  async function attempt(bucket, url, options) {
    const provider = service(bucket);
    if (blocked.has(provider)) { note('provider_stopped', provider, bucket); return null; }
    if (usage[bucket] >= limits[bucket]) { note('request_ceiling', provider, bucket); return null; }
    const wait = Math.max(0, (nextStart.get(provider) ?? 0) - now());
    if (remainingMs() <= wait) { note('execution_deadline', provider, bucket); return null; }
    nextStart.set(provider, now() + wait + limits.minProviderIntervalMs);
    if (wait) await new Promise((resolve) => setTimeout(resolve, wait));
    if (blocked.has(provider) || remainingMs() <= 0) { note('provider_or_deadline_stopped', provider, bucket); return null; }
    if (usage[bucket] >= limits[bucket]) { note('request_ceiling', provider, bucket); return null; }
    usage[bucket]++;
    const controller = new AbortController();
    const timeout = Math.max(1, Math.min(limits.timeoutMs, remainingMs()));
    let timer;
    try {
      const result = await Promise.race([
        jsonFetch(url, { ...options, signal: controller.signal }, { maxResponseBytes: limits.maxResponseBytes }),
        new Promise((_, reject) => { timer = setTimeout(() => { controller.abort(); const error = new Error('Provider timeout'); error.name = 'TimeoutError'; reject(error); }, timeout); }),
      ]);
      return { data: result };
    } catch (error) {
      const status = Number.isInteger(error.status) ? error.status : null;
      note(status === 429 ? 'rate_limited' : error.name === 'TimeoutError' || error.name === 'AbortError' ? 'provider_timeout' : 'provider_failure', provider, bucket);
      if ([401, 403, 429, 432, 433].includes(status)) blocked.add(provider);
      return { error: true, status, retryable: status >= 500 || error.name === 'TimeoutError' || error.name === 'AbortError' };
    } finally { clearTimeout(timer); }
  }
  async function request(bucket, cacheKey, url, options = {}) {
    if (!BUCKETS.includes(bucket)) throw new Error('Invalid provider request bucket');
    const key = `${service(bucket)}:${cacheKey}`;
    if (!cache.has(key)) cache.set(key, slot(async () => {
      for (let retry = 0; retry <= limits.retries; retry++) {
        const result = await attempt(bucket, url, options);
        if (!result || !result.error || !result.retryable || retry === limits.retries) return result;
      }
    }));
    return await cache.get(key);
  }
  return { limits, usage, limitations, note, request, remainingMs, canRequest, replacementState: { discoveryRounds: 0 }, schedulingFailures: new Map(), retrievedAt: new Date(startedAt).toISOString() };
}
