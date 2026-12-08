import { requireTest } from './xendit.mjs';

// Subscription checkout: cards, PH e-wallets, online banking and QR Ph only.
// Express card wallets (Google/Apple Pay) are provider-owned Cards UI, not
// separate channel codes; this list cannot disable those hosted buttons.
export const subscriptionCheckoutChannels = Object.freeze([
  'CARDS', 'GCASH', 'PAYMAYA', 'GRABPAY', 'SHOPEEPAY',
  'BPI_DIRECT_DEBIT', 'BDO_EPAY', 'UBP_DIRECT_DEBIT', 'RCBC_DIRECT_DEBIT',
  'BPI_RECURRING', 'UBP_EADA', 'QRPH',
]);

export const sessionId = value => typeof value === 'string' && /^ps-[a-zA-Z0-9-]{24,64}$/.test(value);
export function checkoutUrl(value) {
  try { const url = new URL(value); return url.protocol === 'https:' && !url.username && !url.password &&
    ['dev.xen.to','checkout-staging.xendit.co'].includes(url.hostname) && !url.port; } catch { return false; }
}
export function checkoutClient(env, fetcher = fetch) {
  const key = requireTest(env);
  return async (path, body) => {
    const response = await fetcher(`https://api.xendit.co${path}`, {
      method: body === undefined ? 'GET' : 'POST',
      headers: { Authorization: `Basic ${btoa(`${key}:`)}`, 'Content-Type':'application/json', ...(path.startsWith('/v3/') ? {'api-version':'2024-11-11'} : {}) },
      ...(body === undefined ? {} : {body:JSON.stringify(body)}), signal:AbortSignal.timeout(20000),
    });
    if (!response.ok) { const error = new Error('Xendit checkout request failed'); error.status=response.status; throw error; }
    return response.json();
  };
}

export function returnTarget(input, env) {
  if (!input || input === 'mobile') return 'anotara-checkout://return';
  const url = new URL(input);
  const configured = (env.get('PAYMENT_WEB_RETURN_ORIGINS') ?? '').split(',').map(x=>x.trim()).filter(Boolean);
  const local = ['localhost','127.0.0.1'].includes(url.hostname) && ['http:','https:'].includes(url.protocol);
  if (url.username || url.password || (!local && !(url.protocol === 'https:' && configured.includes(url.origin)))) throw new Error('Unapproved web return origin');
  return `${url.origin}${url.pathname}`;
}

export function returnLocation(target, paymentId, outcome, env) {
  const checked = returnTarget(target === 'anotara-checkout://return' ? 'mobile' : target, env);
  const params = new URLSearchParams({payment_id:paymentId,outcome});
  return checked === 'anotara-checkout://return' ? `${checked}?${params}` : `${checked}#/payment-return?${params}`;
}

// Provider session status alone is insufficient. A completed session must point
// to an independently verified, fully captured Philippine payment. Channel
// availability comes from the canonical provider session, never from the client.
export async function reconcileSession(admin, provider, session, local) {
  const channels = session.allowed_payment_channels;
  // Xendit represents its unrestricted default as omitted/null/empty. Retain
  // restrictions on older sessions when the provider returns an explicit list.
  const channelCode = value => typeof value === 'string' && /^[A-Z][A-Z0-9_]{0,99}$/.test(value);
  if (channels != null && (!Array.isArray(channels) || !channels.every(channelCode))) throw new Error('Session mismatch');
  if (!sessionId(session.payment_session_id) || session.reference_id !== local.reference ||
      (local.provider_session_id && session.payment_session_id !== local.provider_session_id) ||
      session.country !== 'PH' || session.currency !== 'PHP' || Number(session.amount) !== Number(local.amount) ||
      session.session_type !== 'PAY' || session.mode !== 'PAYMENT_LINK' || !checkoutUrl(session.payment_link_url)) throw new Error('Session mismatch');
  let paymentId = null;
  if (session.status === 'COMPLETED') {
    paymentId = session.payment_id;
    if (!/^py-[a-zA-Z0-9-]{20,64}$/.test(paymentId ?? '')) throw new Error('Missing captured payment');
    const payment = await provider(`/v3/payments/${paymentId}`);
    const total = payment.captures?.reduce((sum,capture)=>sum+Number(capture.capture_amount),0);
    if (payment.payment_id !== paymentId || payment.type !== 'PAY' || payment.status !== 'SUCCEEDED' || payment.currency !== 'PHP' ||
        payment.country !== 'PH' || !channelCode(payment.channel_code) ||
        (channels?.length && !channels.includes(payment.channel_code)) ||
        Number(payment.request_amount) !== Number(local.amount) || total !== Number(local.amount) ||
        (session.payment_request_id && payment.payment_request_id !== session.payment_request_id)) throw new Error('Capture mismatch');
  }
  const {data,error} = await admin.rpc('anotara_record_checkout', {
    p_reference:session.reference_id,p_session_id:session.payment_session_id,p_amount:session.amount,
    p_currency:session.currency,p_status:session.status,p_url:session.payment_link_url,
    p_expires_at:session.expires_at,p_payment_id:paymentId,
  });
  if (error) throw new Error('Could not record checkout');
  return data;
}
