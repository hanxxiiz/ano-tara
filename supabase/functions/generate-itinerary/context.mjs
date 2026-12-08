// This module must only run in the Edge Function. Never return its output to
// the client: even anonymized preferences can reveal information about members.
import { buildGroupProfile } from './preferences.mjs';

export async function loadGenerationContext(userClient, serviceClient, tripId) {
  if (typeof tripId !== 'string' || !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(tripId)) {
    throw new Error('Invalid trip ID');
  }
  const { data: user, error: authError } = await userClient.auth.getUser();
  if (authError || !user?.user) throw new Error('Authentication required');
  const { data: allowed, error: permissionError } = await userClient.rpc('anotara_p3_manage_trip', { p_trip: tripId });
  if (permissionError || allowed !== true) throw new Error('Organizer permission required');

  async function checked(query) {
    const { data, error } = await query;
    if (error) throw new Error('Unable to load trip context');
    return data;
  }
  const trip = await checked(serviceClient.from('trips')
    .select('group_id,destination_name,destination_latitude,destination_longitude,starts_at,ends_at,budget_per_person')
    .eq('id', tripId).single());
  const members = await checked(serviceClient.from('trip_members')
    .select('user_id').eq('trip_id', tripId).eq('membership_status', 'active').eq('response', 'going'));
  const groupMembers = await checked(serviceClient.from('group_members')
    .select('user_id').eq('group_id', trip.group_id).eq('status', 'active'));
  const active = new Set(groupMembers.map((member) => member.user_id));
  const ids = members.map((member) => member.user_id).filter((id) => active.has(id));
  if (!ids.length) throw new Error('No participating members');
  const preferences = await checked(serviceClient.from('member_preferences')
    .select('preferred_activities,dietary_preferences,allergies,budget_preference,travel_pace')
    .in('user_id', ids));
  const existingItems = await checked(serviceClient.from('itinerary_items')
    .select('id,title,description,category,location_name,starts_at,ends_at,latitude,longitude')
    .eq('trip_id', tripId));
  const { group_id: _groupId, ...planningTrip } = trip;
  const collect = (key) => [...new Set(preferences.flatMap((row) =>
    Array.isArray(row[key]) ? row[key].filter((value) => typeof value === 'string') : []))];
  const budgets = preferences.map((row) => Number(row.budget_preference))
    .filter((value, index) => preferences[index].budget_preference != null && Number.isFinite(value) && value >= 0);
  const aggregated = {
    activities: collect('preferred_activities'),
    dietaryPreferences: collect('dietary_preferences'),
    allergies: collect('allergies'),
    travelPaces: [...new Set(preferences.map((row) => row.travel_pace).filter((value) => ['relaxed', 'balanced', 'packed'].includes(value)))],
    ...(budgets.length ? { lowestBudget: Math.min(...budgets) } : {}),
  };
  // Retain the legacy context shape for compatibility. The active pipeline uses
  // only groupProfile, which stays server-side except for minimized projections.
  const groupProfile = buildGroupProfile({ participantCount: ids.length, preferenceRows: preferences, tripBudgetPerPerson: trip.budget_per_person });
  return { trip: planningTrip, preferences: aggregated, groupProfile, existingItems, missingPreferences: ids.length - preferences.length };
}
