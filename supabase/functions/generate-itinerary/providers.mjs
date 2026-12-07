import { preprocessResearch } from './research.mjs';

// Optional bounded transport is used only by the isolated Phase 4 clients.
// Legacy callers retain their existing timeout and JSON response behavior.
export async function jsonFetch(url, options = {}, limits = {}) {
  const response = await fetch(url, { ...options, signal: options.signal ?? AbortSignal.timeout(15000) });
  if (!response.ok) {
    const error = new Error(`Provider request failed (${response.status})`);
    error.status = response.status;
    // Provider codes are useful for diagnosis; never retain response messages,
    // request URLs, headers, model input, or other potentially sensitive data.
    try {
      if (limits.maxResponseBytes) { await response.body?.cancel(); throw error; }
      const payload = await response.json();
      const code = payload?.error?.code;
      if (typeof code === 'string' && /^[a-z0-9_]{1,60}$/i.test(code)) error.providerCode = code;
    } catch { /* The provider may not return JSON. */ }
    throw error;
  }
  if (!limits.maxResponseBytes) return await response.json();
  const reader = response.body?.getReader();
  if (!reader) throw new Error('Invalid provider response');
  const chunks = [];
  let length = 0;
  try {
    while (true) {
      const { value, done } = await reader.read();
      if (done) break;
      length += value.byteLength;
      if (length > limits.maxResponseBytes) throw new Error('Provider response too large');
      chunks.push(value);
    }
  } finally { await reader.cancel().catch(() => {}); }
  const bytes = new Uint8Array(length);
  let offset = 0;
  for (const chunk of chunks) { bytes.set(chunk, offset); offset += chunk.length; }
  try { return JSON.parse(new TextDecoder().decode(bytes)); } catch { throw new Error('Invalid provider JSON'); }
}

export async function groq(config, system, data, maxTokens, model, stage = 'unknown') {
  async function request(selectedModel) { return await jsonFetch('https://api.groq.com/openai/v1/chat/completions', {
    method: 'POST', headers: { authorization: `Bearer ${config.groqKey}`, 'content-type': 'application/json' },
    body: JSON.stringify({ model: selectedModel, temperature: 0.2, max_tokens: maxTokens,
      response_format: { type: 'json_object' }, messages: [
        { role: 'system', content: system }, { role: 'user', content: JSON.stringify(data) },
      ] }),
  }); }
  let result;
  try { result = await request(model); }
  catch (error) {
    console.error('Groq request failed', { stage, status: Number.isInteger(error.status) ? error.status : null, code: error.providerCode ?? null, type: error.name });
    const retryable = error.status === 429 || error.status >= 500 || error.name === 'TimeoutError' ||
      (error.status === 400 && error.providerCode === 'json_validate_failed');
    if (!config.fallbackModel || config.fallbackModel === model || !retryable) throw error;
    try { result = await request(config.fallbackModel); }
    catch (fallbackError) {
      console.error('Groq fallback failed', { stage, status: Number.isInteger(fallbackError.status) ? fallbackError.status : null, code: fallbackError.providerCode ?? null, type: fallbackError.name });
      throw fallbackError;
    }
  }
  const content = result?.choices?.[0]?.message?.content;
  if (typeof content !== 'string') throw new Error('Invalid AI response');
  try { return JSON.parse(content); } catch { throw new Error('Invalid AI JSON'); }
}

export async function research(config, queries) {
  if (!config.tavilyKey || !queries.length) return { results: [], researched: false };
  const responses = await Promise.allSettled(queries.map((query) => jsonFetch('https://api.tavily.com/search', {
    method: 'POST', headers: { authorization: `Bearer ${config.tavilyKey}`, 'content-type': 'application/json' },
    body: JSON.stringify({ query, search_depth: 'basic', max_results: 4, include_raw_content: false, include_images: false, include_answer: false }),
  })));
  const results = preprocessResearch(responses.filter((r) => r.status === 'fulfilled').map((r) => r.value));
  return { results, researched: results.length > 0 };
}

const normalized = (s) => String(s ?? '').toLowerCase().normalize('NFKD').replace(/[^a-z0-9]+/g, ' ').trim();
function matchesLocality(destination, address) {
  // TomTom may omit the province or country from freeformAddress, or call a
  // city simply "Baguio" while the trip says "Baguio City".
  const locality = normalized(String(destination ?? '').split(',')[0]).replace(/\s+city$/, '').trim();
  if (locality.length < 3) return false;
  const fields = [address?.municipality, address?.localName, address?.municipalitySubdivision, address?.freeformAddress];
  return fields.some((field) => (` ${normalized(field)} `).includes(` ${locality} `));
}
function matchReason(name, destination, row, origin) {
  const wanted = normalized(name), found = normalized(row?.poi?.name);
  if (!wanted || !found || (wanted !== found && !(wanted.length >= 6 && (found.includes(wanted) || wanted.includes(found))))) return 'name';
  const lat = row?.position?.lat, lon = row?.position?.lon;
  if (!Number.isFinite(lat) || !Number.isFinite(lon) || Math.abs(lat) > 90 || Math.abs(lon) > 180 || !row.id) return 'position';
  if (origin && Number.isFinite(origin.lat) && Number.isFinite(origin.lon)) {
    const rad = Math.PI / 180, dlat = (lat - origin.lat) * rad, dlon = (lon - origin.lon) * rad;
    const a = Math.sin(dlat / 2) ** 2 + Math.cos(lat * rad) * Math.cos(origin.lat * rad) * Math.sin(dlon / 2) ** 2;
    if (6371 * 2 * Math.asin(Math.min(1, Math.sqrt(a))) > 80) return 'location';
  } else if (!matchesLocality(destination, row?.address)) return 'location';
  return 'match';
}
export function matchPlace(name, destination, row, origin) { return matchReason(name, destination, row, origin) === 'match'; }

export async function findPlace(config, name, destination, origin) {
  const counts = { results: 0, name: 0, position: 0, location: 0, ambiguous: 0 };
  for (const query of [`${name} ${destination}`, name]) {
    const url = new URL(`https://api.tomtom.com/search/2/search/${encodeURIComponent(query)}.json`);
    url.searchParams.set('key', config.tomtomKey); url.searchParams.set('limit', '8');
    if (origin) { url.searchParams.set('lat', String(origin.lat)); url.searchParams.set('lon', String(origin.lon)); }
    const data = await jsonFetch(url);
    const rows = Array.isArray(data.results) ? data.results : [];
    counts.results += rows.length;
    const unique = new Map();
    for (const row of rows) {
      const reason = matchReason(name, destination, row, origin);
      if (reason === 'match') unique.set(row.id, row);
      else counts[reason]++;
    }
    const matches = [...unique.values()];
    if (matches.length === 1) return matches[0];
    if (matches.length > 1) {
      const exact = matches.filter((row) => normalized(row.poi.name) === normalized(name));
      if (exact.length === 1) return exact[0];
      counts.ambiguous++;
      break;
    }
  }
  console.error('TomTom matching counts', counts);
  return null;
}

export async function routeMinutes(config, a, b, runtime = null) {
  const url = new URL(`https://api.tomtom.com/routing/1/calculateRoute/${a.lat},${a.lon}:${b.lat},${b.lon}/json`);
  url.searchParams.set('key', config.tomtomKey);
  const result = runtime
    ? (await runtime.request('tomtomRouting', `route:${a.lat},${a.lon}:${b.lat},${b.lon}`, url))?.data
    : await jsonFetch(url);
  const seconds = result?.routes?.[0]?.summary?.travelTimeInSeconds;
  if (!Number.isFinite(seconds) || seconds < 0) throw new Error('Route unavailable');
  return Math.ceil(seconds / 60);
}
