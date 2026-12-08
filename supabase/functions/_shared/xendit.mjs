export function requireTest(env) {
  const key = env.get('XENDIT_SECRET_KEY');
  // Xendit development keys can use xnd_development without an underscore
  // separator. The production prefix is distinct and must never be accepted.
  if (env.get('XENDIT_MODE') !== 'test' || typeof key !== 'string' ||
      !key.startsWith('xnd_development') || key.length <= 'xnd_development'.length || key !== key.trim()) {
    throw new Error('Xendit test configuration required');
  }
  return key;
}

export function xenditClient(env, fetcher = fetch) {
  const key = requireTest(env);
  return async (path, body) => {
    const response = await fetcher(`https://api.xendit.co/v3/payment_requests${path}`, {
      method: body === undefined ? 'GET' : 'POST',
      headers: { Authorization: `Basic ${btoa(`${key}:`)}`, 'api-version': '2024-11-11', 'Content-Type': 'application/json' },
      ...(body === undefined ? {} : { body: JSON.stringify(body) }),
      signal: AbortSignal.timeout(20000),
    });
    if (!response.ok) {
      const error = new Error('Xendit request failed');
      error.status = response.status;
      throw error;
    }
    return response.json();
  };
}

export async function recordRequest(admin, request) {
  const id = request.payment_request_id;
  if (!/^pr-[0-9a-f-]{36}$/.test(id ?? '') || request.country !== 'PH' ||
      request.currency !== 'PHP' || request.channel_code !== 'QRPH' || request.type !== 'PAY') {
    throw new Error('Unexpected Xendit request');
  }
  const qr = request.actions?.find(a => a.type === 'PRESENT_TO_CUSTOMER' && a.descriptor === 'QR_STRING')?.value;
  if (request.status === 'REQUIRES_ACTION' && (typeof qr !== 'string' || !qr)) throw new Error('Missing QR string');
  const { data, error } = await admin.rpc('anotara_record_xendit', {
    p_reference: request.reference_id, p_request_id: id, p_amount: request.request_amount,
    p_currency: request.currency, p_status: request.status, p_qr: qr ?? null,
    p_expires_at: request.channel_properties?.expires_at ?? null,
  });
  if (error) throw new Error('Could not record provider payment');
  return data;
}

export const json = (body, status = 200) => new Response(JSON.stringify(body), {
  status, headers: { 'Content-Type': 'application/json', 'Cache-Control': 'no-store',
    'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'authorization, apikey, content-type, x-client-info',
    'Access-Control-Allow-Methods': 'POST, OPTIONS' },
});
