import { buildGroupProfile } from '../preferences.mjs';
import { balancedFullDay } from './day-planning.mjs';

// Mock responses only: real place names, synthetic IDs/positions/category data.
// These fixtures do not assert live opening hours, menus or allergy suitability.
export const phase4Context = {
  ...balancedFullDay,
  trip: { ...balancedFullDay.trip, destination_name: 'Baguio City, Philippines', destination_latitude: 16.41, destination_longitude: 120.6, budget_per_person: 8000 },
  groupProfile: buildGroupProfile({ participantCount: 3, tripBudgetPerPerson: 8000, preferenceRows: [
    { preferred_activities: ['Nature Trips', 'Museums'], dietary_preferences: ['Vegan'], allergies: ['Peanuts'], travel_pace: 'relaxed', budget_preference: 2000 },
    { preferred_activities: ['Nature Trips'], dietary_preferences: ['Pescatarian'], allergies: ['Shellfish'], travel_pace: 'packed', budget_preference: 5000 },
    { preferred_activities: ['Sightseeing'], dietary_preferences: [], allergies: [], travel_pace: 'balanced', budget_preference: 5000 },
  ] }),
};

export function poi(id, name, code = 'RESTAURANT', extra = {}) {
  return {
    type: 'POI', id, poi: { name, classifications: code ? [{ code, names: [{ nameLocale: 'en-US', name: code.toLowerCase() }] }] : [] },
    position: { lat: 16.41 + id.length / 100000, lon: 120.6 },
    address: { municipality: 'Baguio', freeformAddress: `${name}, Baguio, Philippines` },
    ...extra,
  };
}

export const restaurantRows = ['Good Taste Restaurant', 'Oh My Gulay', 'Hill Station', 'Cafe by the Ruins', "Arca's Yard", "O Mai Khan"].map((name, index) => poi(`restaurant-${index + 1}`, name));
export const activityRows = [
  ['Burnham Park', 'PARK_RECREATION_AREA'], ['Wright Park', 'PARK_RECREATION_AREA'], ['Baguio Botanical Garden', 'ZOOS_ARBORETA_BOTANICAL_GARDEN'],
  ['Mines View Park', 'SCENIC_PANORAMIC_VIEW'], ['Tam-awan Village', 'IMPORTANT_TOURIST_ATTRACTION'], ['Diplomat Hotel', 'IMPORTANT_TOURIST_ATTRACTION'],
  ['Baguio Museum', 'MUSEUM'], ['BenCab Museum', 'MUSEUM'],
].map(([name, code], index) => poi(`activity-${index + 1}`, name, code));

export function validModelRanking(payload) {
  const restaurants = payload.candidates.filter((candidate) => candidate.kind === 'restaurant');
  const activities = payload.candidates.filter((candidate) => candidate.kind === 'attraction');
  const row = (candidate) => ({ candidateId: candidate.id, mealTypes: candidate.mealTypes, reasonCodes: ['geographic_relevance'], sourceIds: candidate.evidence.find((claim) => claim.claim === 'place_identity_and_location').sourceIds, estimatedDurationMinutes: candidate.estimatedDurationMinutes, preferenceFitScore: 75 });
  return {
    restaurants: restaurants.slice(0, 3).map(row), activities: activities.slice(0, 4).map(row),
    alternatives: { restaurants: restaurants.slice(3).map((candidate) => candidate.id), activities: activities.slice(4).map((candidate) => candidate.id) },
  };
}

export function mockCandidateFetch(requests, overrides = {}) {
  return async (url, options = {}) => {
    const target = new URL(url);
    requests.push({ url: String(url), body: options.body ? JSON.parse(options.body) : null });
    if (target.hostname === 'api.groq.com') {
      const payload = JSON.parse(JSON.parse(options.body).messages[1].content);
      const ranking = overrides.ranking ? overrides.ranking(payload) : validModelRanking(payload);
      return Response.json({ choices: [{ finish_reason: overrides.finishReason ?? 'stop', message: { content: typeof ranking === 'string' ? ranking : JSON.stringify(ranking) } }] });
    }
    if (target.hostname === 'api.tavily.com') {
      const body = JSON.parse(options.body);
      if (overrides.research) return Response.json({ results: overrides.research(body.query) });
      const rows = body.query.includes('restaurants') || body.query.includes('allergen policy') ? restaurantRows : activityRows;
      return Response.json({ results: rows.slice(0, 4).map((row) => ({ title: row.poi.name, url: `https://example.test/${row.id}`, content: `${row.poi.name} is listed in Baguio. Current menu and opening information needs confirmation.` })) });
    }
    if (target.hostname === 'api.tomtom.com') {
      if (!target.pathname.includes('/search/2/')) throw new Error('No routing in Phase 4');
      const query = decodeURIComponent(target.pathname.split('/').at(-1).replace(/\.json$/, '')).toLowerCase();
      if (overrides.tomtom) return Response.json({ results: overrides.tomtom(query, target) });
      if (query.includes('restaurant')) return Response.json({ results: restaurantRows });
      if (query.includes('museum')) return Response.json({ results: activityRows.filter((row) => row.poi.classifications[0].code === 'MUSEUM') });
      if (query.includes('tourist attraction')) return Response.json({ results: activityRows.slice(3, 6) });
      if (query.includes('park')) return Response.json({ results: activityRows.slice(0, 3) });
      return Response.json({ results: [...restaurantRows, ...activityRows].filter((row) => query.includes(row.poi.name.toLowerCase())) });
    }
    throw new Error('Unexpected provider');
  };
}

export const phase4Config = { tomtomKey: 'test-tomtom', tavilyKey: 'test-tavily', groqKey: 'test-groq', itineraryModel: 'test-model' };
export const phase4Options = { limits: { minProviderIntervalMs: 0 }, now: () => Date.parse('2027-01-01T00:00:00Z') };
