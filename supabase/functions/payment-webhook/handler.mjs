import { checkoutClient, reconcileSession, sessionId } from '../_shared/checkout.mjs';
import { json, recordRequest, xenditClient } from '../_shared/xendit.mjs';
export function safeEqual(a, b) {
  if (typeof a !== 'string' || typeof b !== 'string') return false;
  const x = new TextEncoder().encode(a), y = new TextEncoder().encode(b);
  let diff = x.length ^ y.length;
  for (let i = 0; i < Math.max(x.length, y.length); i++) diff |= (x[i] ?? 0) ^ (y[i] ?? 0);
  return diff === 0;
}


export function createPaymentWebhookHandler({ createClient, env, fetcher = fetch, logger = console }) {
  return async req => {
    if (req.method !== 'POST') return json({ error: 'Method not allowed' }, 405);
    const secret = env.get('XENDIT_WEBHOOK_TOKEN');
    if (!secret) return json({ error: 'Webhook not configured' }, 503);
    if (!safeEqual(req.headers.get('x-callback-token') ?? '', secret)) return json({ error: 'Unauthorized' }, 401);
    let stage = 'event_parsing';
    try {
      const text = await req.text();
      if (text.length > 65536) return json({ error: 'Request too large' }, 413);
      let event;
      try { event = JSON.parse(text); } catch { return json({ error: 'Invalid JSON' }, 400); }
      if (!event || typeof event !== 'object') return json({ error: 'Invalid event' }, 400);
      const hosted = ['payment_session.completed','payment_session.expired'].includes(event.event);
      if (!hosted && !['payment.capture','payment.failure','payment_request.expiry'].includes(event.event)) return json({ received: true, ignored: true });
      if (!hosted && event.api_version !== 'v3') return json({ error: 'Invalid API version' }, 400);
      // Payment Session dashboard/v1 events identify the session as data.id;
      // provider session objects and existing callbacks use payment_session_id.
      // Never interpret an embedded payment_request_id as a session ID.
      const explicitSessionId = event.data?.payment_session_id;
      const eventSessionId = event.data?.id;
      if (hosted && explicitSessionId != null && eventSessionId != null && explicitSessionId !== eventSessionId) {
        return json({ error: 'Conflicting session identifiers' }, 400);
      }
      const id = hosted ? (explicitSessionId ?? eventSessionId) : event.data?.payment_request_id;
      if (hosted ? !sessionId(id) : !/^pr-[0-9a-f-]{36}$/.test(id ?? '')) return json({ error: 'Invalid request ID' }, 400);
      stage = 'database_configuration';
      const admin = createClient(env.get('SUPABASE_URL'), env.get('SUPABASE_SERVICE_ROLE_KEY'), { auth: { persistSession: false } });
      stage = 'payment_lookup';
      // Token-verified dashboard samples and other merchant payments need no
      // reconciliation. Check local identity, not body country/currency/status:
      // a known Anotara ID must still be verified even if those fields differ.
      const find = async (column, value) => {
        const result = await admin.from('payments')
          .select('id,provider_reference,provider_request_id,provider_session_id,amount')
          .eq('provider', hosted ? 'xendit_session_test' : 'xendit_test').eq(column, value).maybeSingle();
        if (result.error) throw new Error('Payment lookup failed');
        return result.data;
      };
      let local = await find(hosted ? 'provider_session_id' : 'provider_request_id', id);
      const reference = event.data?.reference_id;
      // A callback can arrive before the creation response stores its provider ID.
      if (!local && typeof reference === 'string' && /^ANOTARA-[0-9a-f-]{36}$/.test(reference)) {
        local = await find('provider_reference', reference);
      }
      if (!local) {
        logger.info('Xendit webhook ignored', { reason: 'unrelated_payment' });
        return json({ received: true, ignored: true, reason: 'unrelated_payment' });
      }
      if (hosted) {
        stage='provider_configuration';
        const provider=checkoutClient(env,fetcher);
        stage='provider_verification';
        const session=await provider(`/sessions/${id}`);
        if (session.payment_session_id!==id) throw new Error('Session identity mismatch');
        stage='payment_recording';
        const payment=await reconcileSession(admin,provider,session,{
          reference:local.provider_reference,provider_session_id:local.provider_session_id,amount:local.amount,
        });
        return json({received:true,status:payment.status});
      }
      // Token authenticates sender; GET validates canonical amount, currency,
      // reference and status. Never trust the webhook body for activation.
      // Provider credentials are needed only for a known local payment. Do not
      // reject unrelated dashboard samples because checkout is misconfigured.
      stage = 'provider_configuration';
      const provider = xenditClient(env, fetcher);
      stage = 'provider_verification';
      const request = await provider(`/${id}`);
      if (request.payment_request_id !== id || request.reference_id !== local.provider_reference ||
          (local.provider_request_id && local.provider_request_id !== id)) throw new Error('Provider identity mismatch');
      stage = 'payment_recording';
      const payment = await recordRequest(admin, request);
      return json({ received: true, status: payment.status });
    } catch (error) {
      // Only fixed stage names and an HTTP status are logged, never payloads,
      // callback tokens, Authorization headers or raw provider/DB errors.
      logger.error('Xendit webhook processing failed', { stage, provider_status: Number.isInteger(error?.status) ? error.status : null });
      // Non-2xx asks Xendit to retry; no raw provider responses or secrets logged.
      return json({ error: 'Could not verify or record payment' }, 503);
    }
  };
}
