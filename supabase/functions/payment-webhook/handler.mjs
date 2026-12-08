// Payment webhook: the payment provider calls this URL to say whether a QR Ph
// payment succeeded or failed. It then runs anotara_settle_payment(), which
// activates the plan (paid) or leaves it unchanged (failed / expired).
//
// No real provider is connected yet. This handler accepts a simple JSON body
//   { "reference": "SIM-...", "status": "paid" | "failed", "reason": "..." }
// protected by a shared secret header. When the team picks a provider
// (PayMongo, Xendit, ...), change parseEvent() and verify() to read that
// provider's event format and check its signature.
//
// Secrets (set with `supabase secrets set`, never written in code):
//   PAYMENT_WEBHOOK_SECRET, plus the built-in SUPABASE_URL and
//   SUPABASE_SERVICE_ROLE_KEY.

const reply = (body, status = 200) => new Response(JSON.stringify(body), {
  status, headers: { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' },
});

// Compares without leaking how many characters matched.
export function safeEqual(a, b) {
  if (typeof a !== 'string' || typeof b !== 'string') return false;
  const x = new TextEncoder().encode(a), y = new TextEncoder().encode(b);
  let diff = x.length ^ y.length;
  for (let i = 0; i < Math.max(x.length, y.length); i++) diff |= (x[i] ?? 0) ^ (y[i] ?? 0);
  return diff === 0;
}

export function parseEvent(input) {
  if (!input || typeof input !== 'object' || Array.isArray(input)) return null;
  const { reference, status, reason } = input;
  if (typeof reference !== 'string' || reference.length < 4 || reference.length > 100) return null;
  if (status !== 'paid' && status !== 'failed') return null;
  if (reason != null && (typeof reason !== 'string' || reason.length > 300)) return null;
  return { reference, paid: status === 'paid', reason: reason ?? null };
}

export function createPaymentWebhookHandler({ createClient, env }) {
  return async (req) => {
    if (req.method !== 'POST') return reply({ error: 'Method not allowed' }, 405);

    const secret = env.get('PAYMENT_WEBHOOK_SECRET');
    if (!secret) return reply({ error: 'Webhook not configured' }, 503);
    if (!safeEqual(req.headers.get('x-webhook-secret') ?? '', secret)) {
      return reply({ error: 'Unauthorized' }, 401);
    }

    let event;
    try {
      const text = await req.text();
      if (text.length > 4096) return reply({ error: 'Request too large' }, 413);
      event = parseEvent(JSON.parse(text));
    } catch {
      event = null;
    }
    if (!event) return reply({ error: 'Invalid payment event' }, 400);

    const admin = createClient(env.get('SUPABASE_URL'), env.get('SUPABASE_SERVICE_ROLE_KEY'), {
      auth: { persistSession: false },
    });
    const { data, error } = await admin.rpc('anotara_settle_payment', {
      p_reference: event.reference, p_paid: event.paid, p_reason: event.reason,
    });
    if (error) {
      console.error('Settling payment failed', { code: error.code ?? 'unknown' });
      if (error.code === 'P0002') return reply({ error: 'Payment not found' }, 404);
      return reply({ error: 'Could not record payment' }, 500);
    }
    return reply({ received: true, status: data?.status ?? null });
  };
}
