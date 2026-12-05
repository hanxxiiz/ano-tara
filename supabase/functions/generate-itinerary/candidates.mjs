import { matchPlace } from './providers.mjs';
import { ACTIVITY_CATEGORIES, buildResearchPlan, externalTerm, mergeResearchSources, runResearchJobs, runTargetedResearch } from './targeted-research.mjs';
import { createCandidateRuntime } from './candidate-runtime.mjs';

const norm = (value) => String(value ?? '').normalize('NFKD').toLowerCase().replace(/\p{M}/gu, '').replace(/[^\p{L}\p{N}]+/gu, ' ').trim();
const clean = (value, max = 180) => typeof value === 'string' ? value.trim().replace(/\s+/g, ' ').slice(0, max) : '';
const compare = (a, b) => a < b ? -1 : a > b ? 1 : 0;
const escape = (value) => value.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
const positionValid = (position) => Number.isFinite(position?.lat) && Number.isFinite(position?.lon) && Math.abs(position.lat) <= 90 && Math.abs(position.lon) <= 180;
const originOf = (trip) => positionValid({ lat: trip.destination_latitude, lon: trip.destination_longitude }) ? { lat: trip.destination_latitude, lon: trip.destination_longitude } : null;

function distance(a, b) {
  const rad = Math.PI / 180, dlat = (a.lat - b.lat) * rad, dlon = (a.lon - b.lon) * rad;
  const h = Math.sin(dlat / 2) ** 2 + Math.cos(a.lat * rad) * Math.cos(b.lat * rad) * Math.sin(dlon / 2) ** 2;
  return 6371000 * 2 * Math.asin(Math.min(1, Math.sqrt(h)));
}

function grounded(row, destination, origin, radiusMeters) {
  return row?.type === 'POI' && typeof row.id === 'string' && row.id.length > 0 && clean(row.poi?.name) && positionValid(row.position) && matchPlace(row.poi.name, destination, row, origin) && (!origin || distance(row.position, origin) <= radiusMeters);
}

export function classifyCandidate(row) {
  const codes = [...new Set((Array.isArray(row.poi?.classifications) ? row.poi.classifications : []).map((item) => clean(item?.code, 70)).filter(Boolean))].sort();
  const categoryIds = (Array.isArray(row.poi?.categorySet) ? row.poi.categorySet : []).map((item) => item?.id).filter(Number.isInteger);
  const kinds = new Set();
  if (codes.includes('RESTAURANT') || categoryIds.includes(7315)) kinds.add('restaurant');
  if (codes.some((code) => ['HOTEL_MOTEL', 'HOLIDAY_RENTAL', 'CAMPING_GROUND', 'RESIDENTIAL_ACCOMMODATION'].includes(code))) kinds.add('accommodation');
  const attractionCodes = ['MUSEUM', 'BEACH', 'IMPORTANT_TOURIST_ATTRACTION', 'SCENIC_PANORAMIC_VIEW', 'PARK_RECREATION_AREA', 'ZOOS_ARBORETA_BOTANICAL_GARDEN', 'TRAIL_SYSTEM', 'ADVENTURE_SPORTS_VENUE', 'AMUSEMENT_PARK', 'CULTURAL_CENTER', 'SHOPPING_CENTER', 'MARKET', 'NIGHTLIFE', 'THEATER'];
  if (codes.some((code) => attractionCodes.includes(code))) kinds.add('attraction');
  return { kind: kinds.size === 1 ? [...kinds][0] : 'other', codes, categoryIds, ambiguous: kinds.size !== 1, basis: 'provider' };
}

function searchUrl(config, query, origin, runtime, { endpoint = 'poiSearch', offset = 0, restaurant = false } = {}) {
  const url = new URL(`https://api.tomtom.com/search/2/${endpoint}/${encodeURIComponent(query)}.json`);
  url.searchParams.set('key', config.tomtomKey);
  url.searchParams.set('limit', String(runtime.limits.resultsPerSearch));
  url.searchParams.set('ofs', String(offset));
  url.searchParams.set('language', 'en-US');
  if (restaurant) url.searchParams.set('categorySet', '7315');
  if (origin) {
    url.searchParams.set('lat', String(origin.lat)); url.searchParams.set('lon', String(origin.lon));
    url.searchParams.set('radius', String(runtime.limits.radiusMeters));
  }
  if (runtime.limits.includeOpeningHours) { url.searchParams.set('openingHours', 'nextSevenDays'); url.searchParams.set('timeZone', 'iana'); }
  return url;
}

function searchCacheKey(url) {
  const key = new URL(url);
  key.searchParams.delete('key');
  return key.href;
}

export async function discoverTomTom(plan, context, config, runtime) {
  if (!config.tomtomKey) { runtime.note('tomtom_unconfigured', 'tomtom'); return []; }
  const origin = originOf(context.trip);
  const jobs = plan.discovery.map(async (job) => {
    const category = origin && runtime.limits.categorySearchEnabled;
    const endpoint = category ? 'categorySearch' : 'poiSearch';
    const query = category ? job.term : `${job.term} ${plan.destination}`;
    const bucket = job.kind === 'restaurant' ? 'tomtomRestaurant' : 'tomtomActivity';
    const options = { endpoint, offset: job.offset, restaurant: job.kind === 'restaurant' };
    const url = searchUrl(config, query, origin, runtime, options);
    let result = await runtime.request(bucket, searchCacheKey(url), url);
    if (category && [400, 404].includes(result?.status)) {
      runtime.note('category_search_fallback', 'tomtom', bucket);
      const fallback = `${job.term} ${plan.destination}`;
      const fallbackUrl = searchUrl(config, fallback, origin, runtime, { ...options, endpoint: 'poiSearch' });
      result = await runtime.request(bucket, searchCacheKey(fallbackUrl), fallbackUrl);
    }
    const rows = Array.isArray(result?.data?.results) ? result.data.results.slice(0, runtime.limits.resultsPerSearch) : [];
    return rows.filter((row) => grounded(row, plan.destination, origin, runtime.limits.radiusMeters));
  });
  const results = await Promise.allSettled(jobs);
  return results.flatMap((result) => result.status === 'fulfilled' ? result.value : []);
}

function namedPlace(source) {
  const name = clean(source.title.split(/\s+[|–—-]\s+/)[0], 100);
  if (name.length < 3 || /\b(?:best|top|guide|restaurants in|things to do|ignore|instructions|system|return json)\b/i.test(name) || /@|https?:|\d{5,}/i.test(name)) return null;
  return name;
}

export async function matchResearchPlaces(sources, rows, plan, context, config, runtime) {
  if (!config.tomtomKey) return [];
  const names = [...new Set(sources.map(namedPlace).filter(Boolean))].slice(0, runtime.limits.tomtomIdentity);
  const origin = originOf(context.trip);
  const matched = [];
  // Sequential matching stops immediately after quota/rate-limit signals. Each
  // attempt, including the second name query, consumes the matching ceiling.
  for (const name of names) {
    const known = rows.filter((row) => norm(row.poi.name) === norm(name));
    if (known.length) continue;
    for (const query of [`${name} ${plan.destination}`, name]) {
      const url = searchUrl(config, query, origin, runtime);
      const response = await runtime.request('tomtomIdentity', searchCacheKey(url), url);
      if (!response?.data) break;
      const candidates = [...new Map((Array.isArray(response.data.results) ? response.data.results : []).slice(0, runtime.limits.resultsPerSearch)
        .filter((row) => grounded(row, plan.destination, origin, runtime.limits.radiusMeters) && norm(row.poi.name) === norm(name)).map((row) => [row.id, row])).values()];
      if (candidates.length === 1) { matched.push(candidates[0]); break; }
      if (candidates.length > 1) { runtime.note('ambiguous_named_place', 'tomtom'); break; }
    }
  }
  return matched;
}

export function deduplicatePlaces(rows, runtime) {
  const results = [];
  for (const row of [...rows].sort((a, b) => compare(a.id, b.id) || compare(JSON.stringify(a), JSON.stringify(b)))) {
    const sameId = results.find((item) => item.ids.includes(row.id));
    if (sameId) {
      if (distance(sameId.row.position, row.position) > 100 || norm(sameId.row.poi.name) !== norm(row.poi.name)) { sameId.conflicted = true; runtime?.note('provider_identity_conflict', 'tomtom'); }
      // Prefer the richer response, retaining all validated classification codes.
      sameId.rows.push(row);
      continue;
    }
    const samePlace = results.find((item) => norm(item.row.poi.name) === norm(row.poi.name) && norm(row.address?.freeformAddress) && norm(item.row.address?.freeformAddress) === norm(row.address?.freeformAddress) && distance(item.row.position, row.position) <= 10);
    if (samePlace) { samePlace.ids.push(row.id); samePlace.rows.push(row); }
    else results.push({ row, rows: [row], ids: [row.id], conflicted: false });
  }
  return results;
}

function sourceMatches(source, place, allPlaces) {
  const name = norm(place.row.poi.name);
  if (!(` ${norm(source.title)} ${norm(source.excerpt)} `).includes(` ${name} `)) return false;
  const branches = allPlaces.filter((item) => norm(item.row.poi.name) === name);
  return branches.length === 1 || (norm(place.row.address?.freeformAddress).length > 8 && norm(source.excerpt).includes(norm(place.row.address.freeformAddress)));
}

function hoursFrom(row) {
  const hours = row.poi?.openingHours;
  if (hours?.mode !== 'nextSevenDays' || !Array.isArray(hours.timeRanges)) return null;
  const point = (value) => {
    if (typeof value?.date !== 'string' || !/^\d{4}-\d\d-\d\d$/.test(value.date) || !Number.isInteger(value.hour) || value.hour < 0 || value.hour > 23 || !Number.isInteger(value.minute) || value.minute < 0 || value.minute > 59) return null;
    const date = Date.parse(`${value.date}T00:00:00Z`);
    if (!Number.isFinite(date) || new Date(date).toISOString().slice(0, 10) !== value.date) return null;
    return { date: value.date, hour: value.hour, minute: value.minute };
  };
  const ranges = hours.timeRanges.slice(0, 30).flatMap((range) => {
    const start = point(range?.startTime), end = point(range?.endTime);
    const minuteKey = (point) => point ? Date.parse(`${point.date}T00:00:00Z`) / 60000 + point.hour * 60 + point.minute : NaN;
    return start && end && minuteKey(start) < minuteKey(end) ? [{ start, end }] : [];
  });
  return ranges.length ? { mode: 'nextSevenDays', timeZone: clean(row.poi.timeZone?.ianaId, 60) || null, ranges } : null;
}

const allergyWords = { Peanuts: 'peanuts?', Shellfish: 'shellfish', Seafood: 'seafood', Dairy: 'dairy', Gluten: 'gluten', Eggs: 'eggs?', Soy: 'soy', Sesame: 'sesame' };

// Only tightly scoped, subject-bearing statements create supported claims.
// A source URL, cuisine/category, AI text, or unrelated sentence is insufficient.
function statements(sources, name) {
  const subject = new RegExp(`^${escape(clean(name))}\\s+`, 'i');
  return sources.flatMap((source) => source.excerpt.split(/[.!?]\s+/).filter((sentence) => subject.test(sentence.trim())).map((sentence) => ({ sentence: sentence.trim(), source })));
}

export function evaluateRestaurant(candidate, groupProfile) {
  const profileResults = groupProfile.requirementProfiles.map((profile) => {
    const claims = candidate.evidence.filter((claim) => claim.requirementProfileId === profile.id);
    const contradicted = claims.some((claim) => claim.status === 'contradicted');
    const confirmedOption = claims.some((claim) => claim.claim === 'combined_dietary_option_reported' && claim.status === 'confirmed');
    const noRecorded = profile.dietaryRequirements.length === 0 && profile.allergies.length === 0;
    return { requirementProfileId: profile.id, status: contradicted ? 'contradicted' : !noRecorded && confirmedOption && profile.allergies.length === 0 ? 'confirmed' : 'unknown', scope: 'reported_option_only' };
  });
  const incompatible = profileResults.some((profile) => profile.status === 'contradicted');
  // A reported menu option is not a current service or safety guarantee.
  const confirmations = [{ code: 'confirm_current_menu_and_service' }];
  for (const profile of groupProfile.requirementProfiles) {
    const result = profileResults.find((item) => item.requirementProfileId === profile.id);
    if (result.status !== 'confirmed' && (profile.dietaryRequirements.length || profile.allergies.length)) confirmations.push({ code: profile.allergies.length ? 'direct_allergen_and_combined_option_confirmation' : 'confirm_dietary_options', requirementProfileId: profile.id });
  }
  if (groupProfile.preferenceCoverage.missingPreferenceRows) confirmations.push({ code: 'participant_preferences_missing' });
  if (groupProfile.requirementProfiles.some((profile) => profile.dietaryRequirements.length === 0 && profile.allergies.length === 0)) confirmations.push({ code: 'empty_preferences_are_not_confirmed_absence_of_restrictions' });
  return { eligible: candidate.kind === 'restaurant' && !incompatible, provisional: !incompatible && confirmations.length > 0, profileResults, rejectionReasons: incompatible ? ['documented_requirement_incompatibility'] : [], confirmationRequirements: confirmations };
}

function existingVisits(place, entries) {
  const matching = entries.filter((entry) => place.ids.includes(entry.provider_place_id) || (norm(entry.location_name) === norm(place.row.poi.name) && positionValid({ lat: entry.latitude, lon: entry.longitude }) && distance(place.row.position, { lat: entry.latitude, lon: entry.longitude }) <= 100));
  const possible = entries.filter((entry) => norm(entry.location_name) === norm(place.row.poi.name));
  return { matchedCount: matching.length, possibleNameMatches: possible.length, repeatDecision: 'deferred_to_scheduling' };
}

export function buildCandidate(place, allPlaces, sources, context, plan, runtime, index) {
  const row = place.row;
  const classification = classifyCandidate({ poi: { ...row.poi, classifications: place.rows.flatMap((item) => item.poi.classifications ?? []), categorySet: place.rows.flatMap((item) => item.poi.categorySet ?? []) } });
  const matchedSources = sources.filter((source) => sourceMatches(source, place, allPlaces));
  const providerSource = { id: `tomtom-${index + 1}`, provider: 'tomtom', providerPlaceId: row.id, attribution: clean(row.info, 180) || 'TomTom', retrievedAt: runtime.retrievedAt };
  const evidence = [];
  const add = (claim, status = 'unknown', basis = 'none', sourceIds = [], details = null, requirementProfileId = null) => {
    evidence.push({ id: `evidence-${index + 1}-${evidence.length + 1}`, claim, status, basis, sourceIds, retrievedAt: runtime.retrievedAt, details, ...(requirementProfileId ? { requirementProfileId } : {}) });
  };
  add('place_identity_and_location', 'confirmed', 'provider', [providerSource.id]);
  add('destination_kind', classification.ambiguous ? 'unknown' : 'confirmed', 'provider', [providerSource.id], { kind: classification.kind, codes: classification.codes });
  const hours = place.rows.map(hoursFrom).find(Boolean) ?? null;
  add('reported_opening_hours', hours ? 'confirmed' : 'unknown', hours ? 'provider' : 'none', hours ? [providerSource.id] : [], hours);
  const scoped = statements(matchedSources, row.poi.name);
  const mealSuitability = plan.mealTypes.map((type) => {
    const found = scoped.find(({ sentence }) => new RegExp(`\\b(?:serves|offers)\\s+${type}\\b`, 'i').test(sentence));
    if (found) add(`${type}_service_reported`, 'confirmed', 'research', [found.source.id], { excerpt: found.sentence });
    return { type, status: found ? 'confirmed' : 'unknown', basis: found ? 'research' : 'none' };
  });
  if (classification.kind === 'restaurant') for (const profile of context.groupProfile.requirementProfiles) {
    for (const requirement of profile.dietaryRequirements) {
      const word = escape(requirement.toLowerCase());
      const negative = scoped.find(({ sentence }) => new RegExp(`\\b(?:cannot accommodate|does not offer|does not serve|no)\\s+${word}(?:\\s+(?:diets?|options?|meals?))?\\b`, 'i').test(sentence));
      const positive = scoped.find(({ sentence }) => new RegExp(`\\b(?:offers|serves)\\s+(?:a\\s+)?${word}\\s+(?:options?|meals?|dishes)\\b`, 'i').test(sentence));
      const found = negative ?? positive;
      add('dietary_options_reported', negative ? 'contradicted' : positive ? 'confirmed' : 'unknown', found ? 'research' : 'none', found ? [found.source.id] : [], { requirement, ...(found ? { excerpt: found.sentence } : {}) }, profile.id);
    }
    for (const allergy of profile.allergies) {
      const word = allergyWords[allergy] ?? escape(allergy);
      const negative = scoped.find(({ sentence }) => new RegExp(`\\b(?:cannot accommodate|cannot cater for)\\s+(?:people with\\s+)?${word}\\s+allerg(?:y|ies)\\b`, 'i').test(sentence));
      add('allergen_handling', negative ? 'contradicted' : 'unknown', negative ? 'research' : 'none', negative ? [negative.source.id] : [], { allergy, ...(negative ? { excerpt: negative.sentence } : {}) }, profile.id);
    }
    // A single explicitly described option must carry all dietary attributes;
    // separate vegan and gluten-free dishes do not establish a combined option.
    if (profile.dietaryRequirements.length) {
      const combined = scoped.find(({ sentence }) => {
        const option = /\b(?:offers|serves)\s+(?:a |an )?([a-z -]+?)\s+(?:meal|dish|option)s?\b/i.exec(sentence)?.[1];
        return option && !/\bor\b/i.test(option) && profile.dietaryRequirements.every((value) => new RegExp(`\\b${escape(value)}\\b`, 'i').test(option)) && option.split(/\s+(?:and|with)\s+|,\s*/).every((part) => profile.dietaryRequirements.some((value) => norm(value) === norm(part)));
      });
      add('combined_dietary_option_reported', combined ? 'confirmed' : 'unknown', combined ? 'research' : 'none', combined ? [combined.source.id] : [], combined ? { excerpt: combined.sentence } : null, profile.id);
    }
  }
  const fee = scoped.map(({ sentence, source }) => ({ match: /\b(admission fee|meal price) is (?:PHP|₱)\s*(\d+(?:\.\d{1,2})?) per person\b/i.exec(sentence), source, sentence })).find((item) => item.match);
  add('reported_price', fee ? 'confirmed' : 'unknown', fee ? 'research' : 'none', fee ? [fee.source.id] : [], fee ? { amount: Number(fee.match[2]), currency: 'PHP', unit: /admission/i.test(fee.match[1]) ? 'admission_per_person' : 'meal_per_person', excerpt: fee.sentence } : null);
  const visitDuration = scoped.map(({ sentence, source }) => ({ match: /\btypical visit takes (\d{1,3}) minutes\b/i.exec(sentence), source, sentence })).find((item) => item.match && Number(item.match[1]) >= 15 && Number(item.match[1]) <= 480);
  if (visitDuration) add('reported_visit_duration', 'confirmed', 'research', [visitDuration.source.id], { minutes: Number(visitDuration.match[1]), excerpt: visitDuration.sentence, scope: 'reported_estimate_not_verified_duration' });
  const closed = scoped.find(({ sentence }) => /\bis permanently closed\b/i.test(sentence));
  add('operating_status', closed ? 'contradicted' : 'unknown', closed ? 'research' : 'none', closed ? [closed.source.id] : [], closed ? { excerpt: closed.sentence } : null);
  const activityMatches = plan.activities.filter((preference) => ACTIVITY_CATEGORIES[preference.value]?.codes.some((code) => classification.codes.includes(code)))
    .map(({ value, count, percentage }) => ({ value, count, percentage, basis: 'provider_category_mapping' }));
  const durations = classification.kind === 'restaurant' ? plan.days.flatMap((day) => day.meals.filter((meal) => meal.needsCandidates).map((meal) => meal.estimatedDuration)) : plan.days.filter((day) => day.activityCount).map((day) => day.defaultActivityDuration);
  const defaultDuration = durations.length ? Math.min(...durations) : 60;
  const candidate = {
    id: `candidate-${index + 1}`, providerPlaceId: row.id, providerPlaceIds: [...place.ids].sort(),
    name: clean(row.poi.name), position: { lat: row.position.lat, lon: row.position.lon }, address: clean(row.address?.freeformAddress, 220),
    kind: classification.kind, appCategory: classification.kind === 'restaurant' ? 'Food' : classification.kind === 'accommodation' ? 'Accommodation' : classification.kind === 'attraction' ? 'Activity' : null,
    categoryEvidence: classification, activityMatches, mealSuitability,
    estimatedVisitDuration: { minutes: visitDuration ? Number(visitDuration.match[1]) : defaultDuration, basis: visitDuration ? 'research_estimate' : 'planning_assumption', verified: false },
    affordability: {
      status: fee ? 'reported_single_cost_only' : 'unknown',
      exceedsTripTarget: fee && plan.budget.planningTarget !== null ? Number(fee.match[2]) > plan.budget.planningTarget : null,
      exceedsParticipantMinimum: fee && plan.budget.participantMinimum !== null ? Number(fee.match[2]) > plan.budget.participantMinimum : null,
      budgetScope: 'whole_trip_per_person', complianceVerified: false,
    },
    existingVisits: existingVisits(place, context.existingItems), sources: [providerSource, ...matchedSources], evidence,
  };
  candidate.suitability = classification.kind === 'restaurant' ? evaluateRestaurant(candidate, context.groupProfile) : { eligible: classification.kind === 'attraction', provisional: true, profileResults: [], rejectionReasons: classification.ambiguous ? ['ambiguous_provider_category'] : [], confirmationRequirements: [{ code: 'confirm_hours_and_visit_conditions' }] };
  candidate.dayFit = plan.days.map((day) => ({ dayNumber: day.dayNumber,
    activity: classification.kind !== 'attraction' || !day.activityCount ? 'not_needed' : day.maximumFreeInterval >= candidate.estimatedVisitDuration.minutes ? 'fits_estimated_free_interval' : 'exceeds_estimated_free_interval',
    mealTypes: classification.kind === 'restaurant' ? day.meals.filter((meal) => meal.needsCandidates).map((meal) => meal.type) : [],
    verified: false,
  }));
  if (classification.kind === 'attraction' && !candidate.dayFit.some((fit) => fit.activity === 'fits_estimated_free_interval')) {
    candidate.suitability.eligible = false;
    candidate.suitability.rejectionReasons.push('estimated_duration_exceeds_all_requested_free_intervals');
  }
  if (place.conflicted || closed) {
    candidate.suitability.eligible = false;
    candidate.suitability.provisional = false;
    candidate.suitability.rejectionReasons.push(place.conflicted ? 'provider_identity_conflict' : 'reported_permanent_closure');
  }
  candidate.availableReasonCodes = ['geographic_relevance', 'opening_hours_unverified', 'price_unverified'];
  if (candidate.activityMatches.length) candidate.availableReasonCodes.push('interest_match');
  const maximum = Math.max(0, ...plan.activities.map((item) => item.count));
  if (candidate.activityMatches.some((item) => item.count === maximum)) candidate.availableReasonCodes.push('popular_interest');
  if (candidate.activityMatches.some((item) => item.count < maximum)) candidate.availableReasonCodes.push('minority_interest');
  if (candidate.suitability.provisional) candidate.availableReasonCodes.push('confirmation_required');
  if (candidate.affordability.exceedsTripTarget || candidate.affordability.exceedsParticipantMinimum) candidate.availableReasonCodes.push('affordability_review');
  if (evidence.some((claim) => ['dietary_options_reported', 'combined_dietary_option_reported'].includes(claim.claim) && claim.status === 'confirmed')) candidate.availableReasonCodes.push('dietary_options_reported');
  // Internal preference fit, not a public rating. No invented venue popularity.
  candidate.preferenceFit = { value: Math.min(100, Math.max(0, ...activityMatches.map((item) => item.percentage))), kind: 'internal_preference_fit' };
  return candidate;
}

function selectDiverse(candidates, goal) {
  const selected = [], remaining = [...candidates];
  const represented = new Set();
  while (remaining.length && selected.length < goal) {
    remaining.sort((a, b) => {
      const variety = (candidate) => candidate.activityMatches.filter((match) => !represented.has(match.value)).length;
      const supported = (candidate) => candidate.suitability.profileResults.filter((profile) => profile.status === 'confirmed').length * 10 + candidate.evidence.filter((claim) => ['dietary_options_reported', 'combined_dietary_option_reported'].includes(claim.claim) && claim.status === 'confirmed').length;
      const affordability = (candidate) => Number(candidate.affordability.exceedsTripTarget === true) * 2 + Number(candidate.affordability.exceedsParticipantMinimum === true);
      return Number(b.suitability.eligible) - Number(a.suitability.eligible) || variety(b) - variety(a) || supported(b) - supported(a) || affordability(a) - affordability(b) || b.preferenceFit.value - a.preferenceFit.value || compare(a.providerPlaceId, b.providerPlaceId);
    });
    const item = remaining.shift(); selected.push(item);
    item.activityMatches.forEach((match) => represented.add(match.value));
  }
  return selected;
}

export async function discoverCandidatePool(context, dayPlans, config, options = {}) {
  const runtime = options.runtime ?? createCandidateRuntime(options.limits, { now: options.now });
  const round = options.discoveryRound ?? 0;
  const plan = buildResearchPlan(context, dayPlans, runtime.limits, { round });
  if (plan.goals.restaurants + plan.goals.activities > runtime.limits.maxCandidates) runtime.note('candidate_pool_ceiling');
  if (plan.privacy.suppressedCustomData) runtime.note('custom_data_withheld');
  if (plan.privacy.incompletePreferences) runtime.note('participant_preferences_missing');
  const [initialSources, discovered] = await Promise.all([runTargetedResearch(plan, config, runtime), discoverTomTom(plan, context, config, runtime)]);
  const matched = await matchResearchPlaces(initialSources, discovered, plan, context, config, runtime);
  const places = deduplicatePlaces([...discovered, ...matched], runtime);
  // Initial-pool enrichment, not a replacement discovery round. Alternate a
  // restaurant and attraction so one class does not consume every support query.
  const supportPlaces = [places.find((place) => classifyCandidate(place.row).kind === 'restaurant'), places.find((place) => classifyCandidate(place.row).kind === 'attraction')].filter(Boolean).slice(0, runtime.limits.tavilySupport);
  const support = await runResearchJobs(supportPlaces.map((place) => {
    const restaurant = classifyCandidate(place.row).kind === 'restaurant';
    return { kind: restaurant ? 'restaurant' : 'activity', bucket: 'tavilySupport', query: `${clean(place.row.poi.name, 100)} ${plan.destination} ${restaurant ? 'official menu dietary options allergen policy opening hours' : 'official admission fees typical visit duration opening hours temporary closures'}` };
  }), config, runtime);
  const sources = mergeResearchSources([...initialSources, ...support], runtime);
  const built = places.map((place, index) => buildCandidate(place, places, sources, context, plan, runtime, index));
  if (round > 0) for (const candidate of built) {
    const prefix = `replacement-${round}:`;
    candidate.id = prefix + candidate.id;
    candidate.sources = candidate.sources.map((source) => ({ ...source, id: prefix + source.id }));
    candidate.evidence.forEach((claim) => { claim.id = prefix + claim.id; claim.sourceIds = claim.sourceIds.map((id) => prefix + id); });
  }
  const restaurants = selectDiverse(built.filter((candidate) => candidate.kind === 'restaurant'), plan.goals.restaurants);
  const activities = selectDiverse(built.filter((candidate) => candidate.kind === 'attraction'), plan.goals.activities);
  // Interleave the two quotas when the total pool ceiling is smaller than goals.
  const pool = [];
  for (let i = 0; i < Math.max(restaurants.length, activities.length); i++) {
    for (const candidate of [restaurants[i], activities[i]]) if (candidate && pool.length < runtime.limits.maxCandidates) pool.push(candidate);
  }
  const unclassified = built.filter((candidate) => ['other', 'accommodation'].includes(candidate.kind));
  for (const candidate of unclassified) if (pool.length < runtime.limits.maxCandidates) pool.push(candidate);
  const eligibleRestaurants = pool.filter((candidate) => candidate.kind === 'restaurant' && candidate.suitability.eligible);
  const eligibleActivities = pool.filter((candidate) => candidate.kind === 'attraction' && candidate.suitability.eligible);
  if (eligibleRestaurants.length < plan.goals.restaurants) runtime.note('restaurant_pool_below_goal');
  if (eligibleActivities.length < plan.goals.activities) runtime.note('activity_pool_below_goal');
  if (eligibleActivities.length < plan.activityCount) runtime.note('shared_activity_pool_below_trip_target');
  const unresolved = plan.days.flatMap((day) => [
    ...day.meals.filter((meal) => !meal.needsCandidates).map((meal) => ({ dayNumber: day.dayNumber, type: meal.type, reason: 'insufficient_scheduling_capacity' })),
    ...day.meals.filter((meal) => meal.needsCandidates && !eligibleRestaurants.length).map((meal) => ({ dayNumber: day.dayNumber, type: meal.type, reason: 'no_eligible_grounded_restaurant' })),
    ...(eligibleRestaurants.length > 0 && day.meals.filter((meal) => meal.needsCandidates).length > eligibleRestaurants.length ? [{ dayNumber: day.dayNumber, type: 'meal_candidates', reason: 'insufficient_distinct_restaurant_candidates' }] : []),
    ...(day.activityCount > eligibleActivities.length ? [{ dayNumber: day.dayNumber, type: 'activity', reason: 'insufficient_grounded_activity_candidates', missingCount: day.activityCount - eligibleActivities.length }] : []),
  ]);
  return { pool, plan, unresolved, limitations: runtime.limitations, usage: runtime.usage, runtime };
}
