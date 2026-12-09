import { loadGenerationContext } from './context.mjs';
import { buildDayPlans } from './day-planning.mjs';
import { generateDraft } from './pipeline.mjs';

const cors = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type', 'Access-Control-Allow-Methods': 'POST, OPTIONS' };
const reply = (body, status = 200) => new Response(JSON.stringify(body), { status, headers: { ...cors, 'content-type': 'application/json' } });

// The injected SDK/environment keep the actual HTTP/auth/quota path testable
// under Node. Provider orchestration is always the production generateDraft.
export function createGenerationHandler({ createClient, env }) {
  return async (req) => {
    const startedAt = Date.now();
    if (req.method === 'OPTIONS') return new Response(null, { headers: cors });
    if (req.method !== 'POST') return reply({ error: 'Method not allowed' }, 405);
    const authorization = req.headers.get('Authorization');
    if (!authorization?.startsWith('Bearer ')) return reply({ error: 'Authentication required' }, 401);
    const url = env.get('SUPABASE_URL'), anon = env.get('SUPABASE_ANON_KEY'), serviceKey = env.get('SUPABASE_SERVICE_ROLE_KEY');
    const config = { groqKey: env.get('GROQ_API_KEY'), itineraryModel: env.get('GROQ_ITINERARY_MODEL'), tavilyKey: env.get('TAVILY_API_KEY'), tomtomKey: env.get('TOMTOM_API_KEY') };
    if (!url || !anon || !serviceKey || !config.groqKey || !config.itineraryModel || !config.tomtomKey) return reply({ error: 'Service is not configured' }, 503);
    let input;
    try {
      const body = await req.text();
      if (body.length > 8000) return reply({ error: 'Request too large' }, 413);
      input = JSON.parse(body);
      if (!input || typeof input !== 'object' || Array.isArray(input)) throw new Error();
    } catch { return reply({ error: 'Invalid request' }, 400); }
    const user = createClient(url, anon, { global: { headers: { Authorization: authorization } }, auth: { persistSession: false } });
    const service = createClient(url, serviceKey, { auth: { persistSession: false } });
    try {
      const context = await loadGenerationContext(user, service, input.trip_id);
      // Pure validation before charging; never trust client destination, entries,
      // preferences, provider budgets, or an alleged successful quota check.
      buildDayPlans(context, input);
      if (!context.trip.destination_name?.trim()) throw new Error('Trip destination and valid dates are required');
      // Exactly one atomic authorization/quota charge, never inside replacement.
      const { error } = await user.rpc('anotara_request_itinerary_generation', { p_trip_id: input.trip_id, p_input_data: {} });
      if (error) {
        console.error('Itinerary generation: quota or authorization check failed', { code: error.code });
        if (error.hint === 'quota_exceeded:ai_generations') {
          return reply({ error: 'You have reached your AI generation limit for this plan period.', code: 'quota_exceeded:ai_generations' }, 403);
        }
        return reply({ error: 'Unable to start generation; check permissions and your AI quota.' }, 403);
      }
      return reply(await generateDraft(context, input, config, { startedAt }));
    } catch (error) {
      const message = error instanceof Error ? error.message : '';
      if (message === 'Authentication required') return reply({ error: message }, 401);
      if (message === 'Organizer permission required') return reply({ error: message }, 403);
      if (['Invalid trip ID', 'No participating members', 'Trip destination and valid dates are required', 'Trip dates are required for day planning', 'Trips must be between 1 and 14 days', 'Invalid selected day', 'Invalid generation scope'].includes(message)) return reply({ error: message }, 400);
      console.error('Itinerary generation failed', { reason: message === 'Unable to load trip context' ? message : 'unexpected error', type: error instanceof Error ? error.name : 'unknown' });
      return reply({ error: 'Unable to generate a verified draft. Please try again.' }, 502);
    }
  };
}
