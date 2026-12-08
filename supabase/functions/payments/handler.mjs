import { json, recordRequest, xenditClient } from '../_shared/xendit.mjs';
import { checkoutClient, returnTarget, reconcileSession, sessionId, subscriptionCheckoutChannels } from '../_shared/checkout.mjs';

export function createPaymentsHandler({ createClient, env, fetcher = fetch }) {
  return async req => {
    if (req.method === 'OPTIONS') return json({});
    if (req.method !== 'POST') return json({ error: 'Method not allowed' }, 405);
    try {
      const authorization = req.headers.get('authorization');
      if (!authorization?.startsWith('Bearer ')) return json({ error: 'Sign-in required' }, 401);
      const user = createClient(env.get('SUPABASE_URL'), env.get('SUPABASE_ANON_KEY'), {
        global: { headers: { Authorization: authorization } }, auth: { persistSession: false },
      });
      const identity = await user.auth.getUser(authorization.slice(7));
      if (identity.error || !identity.data.user) return json({ error: 'Sign-in required' }, 401);
      const provider = checkoutClient(env, fetcher); // Authenticate before provider configuration.
      const text = await req.text();
      if (text.length > 4096) return json({ error: 'Request too large' }, 413);
      let input;
      try { input = JSON.parse(text); } catch { return json({ error: 'Invalid JSON' }, 400); }
      if (!input || typeof input !== 'object' || Array.isArray(input)) return json({ error: 'Invalid request' }, 400);
      const { action, plan_id, payment_id } = input;
      let target;
      if (action === 'create') { try { target=returnTarget(input.return_url,env); } catch { return json({error:'Unapproved return URL'},400); } }
      const admin = createClient(env.get('SUPABASE_URL'), env.get('SUPABASE_SERVICE_ROLE_KEY'), { auth: { persistSession: false } });
      let payment;
      if (action === 'create') {
        if (!['plus', 'trip_pass'].includes(plan_id)) return json({ error: 'Invalid plan' }, 400);
        const result = await user.rpc('anotara_create_payment', { p_plan_id: plan_id });
        if (result.error) return json({ error: result.error.message, hint: result.error.hint }, 409);
        payment = result.data;
        if (payment.create_required) {
          const saved = await admin.from('payments').update({checkout_return_url:target}).eq('id',payment.payment_id);
          if (saved.error) throw new Error('Could not save return target');
          const bridge = `${env.get('SUPABASE_URL')}/functions/v1/payment-return?payment_id=${payment.payment_id}`;
          const session = await provider('/sessions', {
            reference_id:payment.reference,session_type:'PAY',mode:'PAYMENT_LINK',country:'PH',currency:'PHP',amount:payment.amount,
            allowed_payment_channels:subscriptionCheckoutChannels,
            allow_save_payment_method:'DISABLED',
            description:`Anotara ${plan_id}`, expires_at:payment.expires_at,
            success_return_url:`${bridge}&outcome=success`,cancel_return_url:`${bridge}&outcome=cancel`,
          });
          return json(await reconcileSession(admin,provider,session,payment));
        }
      } else if (action === 'status' || action === 'cancel') {
        if (typeof payment_id !== 'string') return json({ error: 'Invalid payment ID' }, 400);
        const result = await user.rpc('anotara_get_payment_status', { p_payment_id: payment_id });
        if (result.error) return json({ error: 'Payment not found' }, 404);
        payment = result.data;
      } else return json({ error: 'Invalid action' }, 400);
      // Continue reconciling already-issued QR payments, but never create new ones.
      if (payment.provider === 'xendit_test' && payment.provider_request_id) {
        if (action === 'cancel') return json({error:'Legacy checkout cannot be cancelled here'},409);
        const request=await xenditClient(env,fetcher)(`/${payment.provider_request_id}`);
        if (request.reference_id!==payment.reference || request.payment_request_id!==payment.provider_request_id) throw new Error('Provider mismatch');
        return json(await recordRequest(admin,request));
      }
      if (payment.provider !== 'xendit_session_test' || !sessionId(payment.provider_session_id)) {
        return json({error:'Checkout creation is unresolved; contact support before retrying'},409);
      }
      if (action === 'cancel' && payment.status === 'pending') {
        // A completed payment can race cancellation. Always reconcile GET below.
        try { await provider(`/sessions/${payment.provider_session_id}/cancel`,{}); }
        catch (error) { if (error.status !== 400 && error.status !== 409) throw error; }
      }
      const session=await provider(`/sessions/${payment.provider_session_id}`);
      return json(await reconcileSession(admin,provider,session,payment));
    } catch {
      return json({error:'Payment provider unavailable; retry status or contact support'},503);
    }
  };
}
