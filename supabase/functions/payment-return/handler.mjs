import { returnLocation } from '../_shared/checkout.mjs';
export function createReturnHandler({createClient,env}) {
  return async req => {
    if (req.method!=='GET') return new Response(null,{status:405});
    const url=new URL(req.url), id=url.searchParams.get('payment_id'), outcome=url.searchParams.get('outcome');
    if (!/^[0-9a-f-]{36}$/.test(id??'') || !['success','cancel'].includes(outcome)) return new Response('Invalid checkout return',{status:400});
    try {
      const admin=createClient(env.get('SUPABASE_URL'),env.get('SUPABASE_SERVICE_ROLE_KEY'),{auth:{persistSession:false}});
      const {data,error}=await admin.from('payments').select('checkout_return_url').eq('id',id).eq('provider','xendit_session_test').maybeSingle();
      if (error) return new Response('Return service unavailable',{status:503});
      if (!data?.checkout_return_url) return new Response('Checkout not found',{status:404});
      const location=returnLocation(data.checkout_return_url,id,outcome,env);
      const headers={'Cache-Control':'no-store','Referrer-Policy':'no-referrer'};
      // Supabase's default functions domain serves HTML as text/plain. A direct
      // redirect reliably hands the fixed custom scheme to the installed app.
      return new Response(null,{status:303,headers:{...headers,Location:location}});
    } catch { return new Response('Invalid checkout return configuration',{status:503}); }
  };
}
