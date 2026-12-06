import { preprocessResearch } from './research.mjs';
import { phase4Limits } from './candidate-runtime.mjs';

export const ACTIVITY_CATEGORIES = Object.freeze({
  Beaches: { query: 'beach', codes: ['BEACH'] },
  'Food Trips': { query: 'tourist attraction', codes: [] },
  Sightseeing: { query: 'tourist attraction', codes: ['IMPORTANT_TOURIST_ATTRACTION', 'SCENIC_PANORAMIC_VIEW'] },
  Hiking: { query: 'hiking trail', codes: ['TRAIL_SYSTEM', 'ADVENTURE_SPORTS_VENUE'] },
  Museums: { query: 'museum', codes: ['MUSEUM'] },
  Shopping: { query: 'shopping center', codes: ['SHOPPING_CENTER', 'MARKET'] },
  Nightlife: { query: 'nightlife', codes: ['NIGHTLIFE'] },
  'Nature Trips': { query: 'park', codes: ['PARK_RECREATION_AREA', 'ZOOS_ARBORETA_BOTANICAL_GARDEN'] },
});
const identityPattern = /@|https?:|www\.|\b[\da-f]{8}-[\da-f-]{27,}\b|\d{5,}|\b(?:my|our|i am|i'm|name|email|phone|contact|member|user|address)\b/i;

// Conservative disclosure filter, not a guarantee of anonymization. Keep full
// custom requirements server-side; suppressed terms remain unknown constraints.
export function externalTerm(value, max = 70, geographic = false) {
  if (typeof value !== 'string') return null;
  const clean = value.normalize('NFC').trim().replace(/\s+/g, ' ');
  const characters = geographic ? /^[\p{L}\p{M}\p{N} .,&'()/-]+$/u : /^[\p{L}\p{M} ,&'()/-]+$/u;
  return clean.length >= 2 && clean.length <= max && !identityPattern.test(clean) && characters.test(clean) ? clean : null;
}

export function minimizedRequirements(groupProfile) {
  const profiles = groupProfile.requirementProfiles.map((profile) => ({
    id: profile.id,
    dietaryRequirements: profile.dietaryRequirements.map((value) => externalTerm(value)).filter(Boolean),
    allergies: profile.allergies.map((value) => externalTerm(value)).filter(Boolean),
    undisclosedRequirements: profile.dietaryRequirements.some((value) => !externalTerm(value)) || profile.allergies.some((value) => !externalTerm(value)),
  }));
  return profiles.slice(0, 8);
}

export function buildResearchPlan(context, dayPlans, overrides = {}, { round = 0 } = {}) {
  const limits = phase4Limits(overrides);
  const group = context.groupProfile;
  if (!group || !Array.isArray(dayPlans)) throw new Error('GroupProfile and DayPlans are required');
  const destination = externalTerm(context.trip.destination_name, 160, true);
  if (!destination) throw new Error('Destination cannot be safely used for research');
  const activities = group.activities.filter((item) => externalTerm(item.value)).map(({ value, count, percentage }) => ({ value, count, percentage }));
  const requirementProfiles = minimizedRequirements(group);
  const days = dayPlans.map((day) => ({
    dayNumber: day.dayNumber, date: day.date,
    activityCount: Math.max(0, day.activityTarget.remainingCount),
    availableMinutes: day.capacity.availableMinutes,
    defaultActivityDuration: day.capacity.defaultActivityDuration,
    maximumFreeInterval: Math.max(0, ...day.availableIntervals.map((interval) => interval.end - interval.start)),
    meals: day.meals.filter((meal) => !['covered_existing', 'not_applicable'].includes(meal.status)).map((meal) => ({
      type: meal.type,
      needsCandidates: meal.candidateIntervals.some((interval) => interval.end - interval.start >= meal.estimatedDuration),
      estimatedDuration: meal.estimatedDuration,
    })),
    capacityUncertain: day.capacity.uncertain,
  }));
  const mealTypes = [...new Set(days.flatMap((day) => day.meals.filter((meal) => meal.needsCandidates).map((meal) => meal.type)))];
  const activityCount = days.reduce((sum, day) => sum + day.activityCount, 0);
  const mealCount = days.reduce((sum, day) => sum + day.meals.filter((meal) => meal.needsCandidates).length, 0);
  const restaurantTarget = Math.min(limits.maxCandidates, limits.maxRestaurants, Math.max(0, ...days.map((day) => day.meals.filter((meal) => meal.needsCandidates).length)) * limits.alternativesMultiplier);
  const activityTarget = Math.min(limits.maxCandidates, limits.maxActivities, activityCount * limits.alternativesMultiplier);
  // Project only group bounds; keep individual range counts server-side.
  const preferredMinimum = group.budget.participantRanges.length
    ? Math.max(...group.budget.participantRanges.map((range) => range.min)) : null;
  const budget = {
    planningTarget: group.budget.planningTarget,
    participantMinimum: group.budget.participantMinimum,
    preferredMinimum,
    preferredRangesOverlap: preferredMinimum === null ? null : preferredMinimum <= group.budget.participantMinimum,
    source: group.budget.source, scope: group.budget.scope,
  };
  const affordability = budget.planningTarget === null ? 'prices fees and affordability' : 'budget friendly prices fees';
  const pace = ['relaxed', 'balanced', 'packed'].includes(group.pace.chosen) ? group.pace.chosen : 'balanced';
  // Reserve a query for minority interests, rather than spending every query on
  // the largest count. Both query kinds are shared across all requested dates.
  const top = activities.slice(0, 2).map((item) => item.value).join(' ') || 'sightseeing nature museums';
  const minority = activities.at(-1)?.value ?? 'varied attractions';
  const activityQueries = activityTarget ? [
    `${destination} ${top} ${pace} visits ${affordability} opening hours`,
    `${destination} ${minority} varied experiences visit duration admission temporary closures`,
  ].slice(0, limits.tavilyActivity) : [];
  const combinations = [...new Set(requirementProfiles.map((profile) => [...profile.dietaryRequirements, ...profile.allergies.map((value) => `${value} allergy`)].join(' and ')).filter(Boolean))];
  const restaurantQueries = restaurantTarget ? [
    `${destination} restaurants ${mealTypes.join(' ')} ${affordability} menus opening hours`,
    `${destination} restaurants ${combinations.slice(0, 3).join('; ')} dietary options menu allergen policy`,
  ].slice(0, limits.tavilyRestaurant) : [];
  if (round > 0) {
    const focus = round === 1 ? 'additional alternatives' : 'other local venues';
    activityQueries.forEach((query, index) => { activityQueries[index] = `${focus} ${query}`; });
    restaurantQueries.forEach((query, index) => { restaurantQueries[index] = `${focus} ${query}`; });
  }
  const orderedInterests = activities.length > 2 ? [activities[0], activities.at(-1), ...activities.slice(1, -1)] : activities;
  const discoveryTerms = [...new Set(orderedInterests.map((item) => ACTIVITY_CATEGORIES[item.value]?.query ?? externalTerm(item.value)).filter(Boolean))];
  if (!discoveryTerms.length) discoveryTerms.push('tourist attraction', 'museum', 'park');
  const suppressed = group.activities.length !== activities.length || group.requirementProfiles.length > requirementProfiles.length || requirementProfiles.some((profile) => profile.undisclosedRequirements);
  return {
    destination, days, activities, requirementProfiles, budget, pace, mealTypes,
    activityCount, mealCount,
    goals: { restaurants: restaurantTarget, activities: activityTarget },
    activityQueries, restaurantQueries,
    discovery: [
      ...(restaurantTarget ? Array.from({ length: Math.min(limits.tomtomRestaurant, Math.ceil(restaurantTarget / limits.resultsPerSearch)) }, (_, i) => ({ kind: 'restaurant', term: 'restaurant', offset: (i + round) * limits.resultsPerSearch })) : []),
      ...(activityTarget ? discoveryTerms.slice(0, limits.tomtomActivity).map((term) => ({ kind: 'attraction', term, offset: round * limits.resultsPerSearch })) : []),
    ],
    privacy: { suppressedCustomData: suppressed, incompletePreferences: group.preferenceCoverage.missingPreferenceRows > 0 },
  };
}

export async function runTargetedResearch(plan, config, runtime) {
  const jobs = [
    ...plan.activityQueries.map((query) => ({ query, kind: 'activity', bucket: 'tavilyActivity' })),
    ...plan.restaurantQueries.map((query) => ({ query, kind: 'restaurant', bucket: 'tavilyRestaurant' })),
  ];
  return await runResearchJobs(jobs, config, runtime);
}

export async function runResearchJobs(jobs, config, runtime) {
  const results = await Promise.allSettled(jobs.map(async (job) => {
    if (!config.tavilyKey) { runtime.note('tavily_unconfigured', 'tavily'); return []; }
    const query = job.query.slice(0, 450);
    const response = await runtime.request(job.bucket, `search:${query.toLowerCase()}`, 'https://api.tavily.com/search', {
      method: 'POST', headers: { authorization: `Bearer ${config.tavilyKey}`, 'content-type': 'application/json' },
      body: JSON.stringify({ query, search_depth: 'basic', auto_parameters: false, max_results: 4, include_raw_content: false, include_answer: false, include_images: false }),
    });
    return preprocessResearch(response?.data ? [response.data] : [], { maxResults: 4, maxContent: runtime.limits.sourceCharacters }).map((source) => ({ ...source, kind: job.kind }));
  }));
  const sources = mergeResearchSources(results.flatMap((result) => result.status === 'fulfilled' ? result.value : []), runtime);
  if (jobs.length && config.tavilyKey && !sources.length) runtime.note('research_empty', 'tavily');
  return sources;
}

export function mergeResearchSources(sources, runtime) {
  const byUrl = new Map();
  for (const source of sources) {
    const previous = byUrl.get(source.url);
    const content = source.content ?? source.excerpt;
    if (typeof content !== 'string') continue;
    if (!previous || content.length > previous.content.length) byUrl.set(source.url, { ...source, content });
  }
  return [...byUrl.values()].sort((a, b) => a.url < b.url ? -1 : a.url > b.url ? 1 : 0).slice(0, runtime.limits.maxSources)
    .map((source, index) => ({ id: `research-${index + 1}`, title: source.title, url: source.url, excerpt: source.content, kind: source.kind, retrievedAt: runtime.retrievedAt }));
}
