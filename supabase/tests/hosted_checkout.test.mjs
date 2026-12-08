import { describe, before, beforeEach, after, test } from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { PGlite } from '@electric-sql/pglite';
import { reconcileSession, returnTarget, returnLocation } from '../functions/_shared/checkout.mjs';
import { createPaymentsHandler } from '../functions/payments/handler.mjs';
import { createPaymentWebhookHandler } from '../functions/payment-webhook/handler.mjs';
import { createReturnHandler } from '../functions/payment-return/handler.mjs';
const sid='ps-000000000000000000000001', pid='py-00000000-0000-0000-0000-000000000001';
const uid='00000000-0000-0000-0000-000000000001';
const env={get:n=>({XENDIT_MODE:'test',XENDIT_SECRET_KEY:'xnd_developmentfixture',XENDIT_WEBHOOK_TOKEN:'token',SUPABASE_URL:'https://example.supabase.co',SUPABASE_SERVICE_ROLE_KEY:'service',PAYMENT_WEB_RETURN_ORIGINS:'https://app.example.test'})[n]};
const local={payment_id:uid,reference:`ANOTARA-${uid}`,amount:199,provider:'xendit_session_test',provider_session_id:sid,status:'pending',expires_at:'2030-01-01T01:00:00Z'};
const session={payment_session_id:sid,reference_id:local.reference,amount:199,currency:'PHP',country:'PH',session_type:'PAY',mode:'PAYMENT_LINK',status:'ACTIVE',payment_link_url:'https://dev.xen.to/test',allowed_payment_channels:['GCASH','PAYMAYA'],expires_at:local.expires_at};
const capture={payment_id:pid,payment_request_id:'pr-test',type:'PAY',status:'SUCCEEDED',country:'PH',currency:'PHP',channel_code:'GCASH',request_amount:199,captures:[{capture_amount:199}]};
function harness({state='ACTIVE',unknown=false,dbError=false,badAuth=false,providerError=false}={}) {
 const rpc=[],http=[],reads=[],updates=[];
 const createClient=()=>({auth:{getUser:async()=>({data:{user:badAuth?null:{id:uid}},error:badAuth})},
   from:table=>{let mutation=false; const filters={}; const q={select:()=>q,eq:(column,value)=>{filters[column]=value;return q;},update:value=>{mutation=true;updates.push(value);return q;},
     maybeSingle:async()=>{reads.push({table,...filters});return {data:unknown?null:{id:uid,provider_reference:local.reference,provider_session_id:sid,amount:199,checkout_return_url:'anotara-checkout://return'},error:dbError?{}:null};},
     then:resolve=>resolve({error:mutation&&dbError?{}:null})};return q;},
   rpc:async(name,args)=>{rpc.push({name,args}); if(name==='anotara_create_payment') return {data:{...local,provider_session_id:null,create_required:true}};
     if(name==='anotara_get_payment_status')return {data:local};
     return {data:{...local,status:args.p_status==='COMPLETED'?'paid':args.p_status==='CANCELED'?'cancelled':'pending'},error:dbError?{}:null};},
 });
 const fetcher=async(url,options)=>{http.push({url,options});
   const value=url.includes('/v3/payments/')?capture:{...session,status:url.endsWith('/cancel')?'CANCELED':state,...(state==='COMPLETED'?{payment_id:pid,payment_request_id:'pr-test'}:{})};
   return new Response(JSON.stringify(value),{status:providerError?500:200});};
 return {rpc,http,reads,updates,provider:async()=>capture,admin:createClient(),
   handler:createPaymentsHandler({createClient,env,fetcher}),webhook:createPaymentWebhookHandler({createClient,env,fetcher,logger:{info(){},error(){}}}),
   bridge:createReturnHandler({createClient,env})};
}
const post=(body,headers={authorization:'Bearer jwt'})=>new Request('https://example.test',{method:'POST',headers,body:JSON.stringify(body)});
test('hosted create fixes backend price and four channel groups, ignoring client overrides',async()=>{
 const h=harness();assert.equal((await h.handler(post({action:'create',plan_id:'plus',amount:1,country:'ID',currency:'IDR',allowed_payment_channels:['GCASH'],return_url:'http://localhost:5000/'}))).status,200);
 const request=JSON.parse(h.http[0].options.body);
 assert.equal(request.amount,199);assert.equal(request.mode,'PAYMENT_LINK');
 assert.deepEqual(request.allowed_payment_channels,[
  'CARDS','GCASH','PAYMAYA','GRABPAY','SHOPEEPAY',
  'BPI_DIRECT_DEBIT','BDO_EPAY','UBP_DIRECT_DEBIT','RCBC_DIRECT_DEBIT',
  'BPI_RECURRING','UBP_EADA','QRPH',
 ]);
 assert.equal(request.country,'PH');assert.equal(request.currency,'PHP');
 assert.match(request.success_return_url,/functions\/v1\/payment-return\?payment_id=.*outcome=success/);
 assert.equal(h.rpc.at(-1).name,'anotara_record_checkout');assert.equal(h.rpc.at(-1).args.p_payment_id,null);
});

test('previously issued unrestricted sessions still verify wallets, QRPH, cards and banking captures',async()=>{
 for(const channels of [undefined,null,[],['GCASH','PAYMAYA','QRPH','CARDS','BPI']]) {
  for(const channel of ['GCASH','PAYMAYA','QRPH','CARDS','BPI']) {
   const h=harness();
   await reconcileSession(h.admin,async()=>({...capture,channel_code:channel}),
    {...session,allowed_payment_channels:channels,status:'COMPLETED',payment_id:pid,payment_request_id:'pr-test'},local);
   assert.equal(h.rpc.length,1);assert.equal(h.rpc[0].args.p_payment_id,pid);
  }
 }
});

test('additional channels cannot bypass identity, region, currency, amount or capture verification',async()=>{
 const complete={...session,allowed_payment_channels:null,status:'COMPLETED',payment_id:pid,payment_request_id:'pr-test'};
 for(const override of [
  {payment_id:'py-other'},{payment_request_id:'pr-other'},{type:'AUTHORIZATION'},{status:'PENDING'},
  {country:'ID'},{currency:'IDR'},{request_amount:1},{captures:[{capture_amount:198}]},
  {channel_code:null},{channel_code:''},{channel_code:'untrusted channel'},
 ]) {
  const h=harness();
  await assert.rejects(reconcileSession(h.admin,async()=>({...capture,channel_code:'QRPH',...override}),complete,local),/Capture mismatch/);
  assert.equal(h.rpc.length,0);
 }
 const h=harness();
 await assert.rejects(reconcileSession(h.admin,async()=>({...capture,channel_code:'CARDS'}),
  {...complete,allowed_payment_channels:['GCASH','PAYMAYA']},local),/Capture mismatch/);
 for(const channels of ['CARDS',[null],[''],['invalid channel']]) {
  await assert.rejects(reconcileSession(h.admin,h.provider,{...complete,allowed_payment_channels:channels},local),/Session mismatch/);
 }
 assert.equal(h.rpc.length,0);
});
test('completed session activates only after independent full capture verification',async()=>{
 const h=harness({state:'COMPLETED'});const response=await h.handler(post({action:'status',payment_id:uid}));
 assert.equal((await response.json()).status,'paid');assert.equal(h.http.length,2);
 assert.equal(h.rpc.at(-1).args.p_payment_id,pid);
 const bad={...capture,captures:[{capture_amount:1}]};
 await assert.rejects(reconcileSession(h.admin,async()=>bad,{...session,status:'COMPLETED',payment_id:pid},local),/Capture mismatch/);
 await assert.rejects(reconcileSession(h.admin,h.provider,{...session,status:'COMPLETED'},local),/Missing captured/);
 await assert.rejects(reconcileSession(h.admin,h.provider,{...session,amount:1},local),/Session mismatch/);
});
test('user endpoints require authentication and reject open redirect origins',async()=>{
 const h=harness({badAuth:true});assert.equal((await h.handler(post({action:'create',plan_id:'plus'}))).status,401);
 const normal=harness();assert.equal((await normal.handler(post({action:'create',plan_id:'plus',return_url:'https://evil.test/'}))).status,400);
 assert.equal(normal.http.length,0);
});
test('session webhooks require token, correlate locally and preserve provider outages',async()=>{
 const event={event:'payment_session.completed',data:{payment_session_id:sid,reference_id:local.reference}};
 const h=harness({state:'COMPLETED'});assert.equal((await h.webhook(post(event,{}))).status,401);
 assert.equal((await h.webhook(post(event,{'x-callback-token':'token'}))).status,200);
 assert.equal(h.rpc.at(-1).args.p_payment_id,pid);
 const unknown=harness({unknown:true});assert.equal((await unknown.webhook(post(event,{'x-callback-token':'token'}))).status,200);
 assert.equal(unknown.http.length,0);assert.equal(unknown.rpc.length,0);
 const failure=harness({providerError:true});assert.equal((await failure.webhook(post(event,{'x-callback-token':'token'}))).status,503);
});

const dashboardSession = {
 api_version:'v1', event:'payment_session.completed', data:{
   id:'ps-579c8d61f23fa4ca35e52da4',payment_request_id:'pr-8363892-f4d9-421c-dhdy-jdh9e30380',
   reference_id:'test_session',country:'ID',currency:'IDR',session_type:'SAVE',status:'COMPLETED',
 },
};
test('both v1 dashboard session samples use data.id and are ignored without writes or provider calls',async()=>{
 for(const [event,status] of [['payment_session.completed','COMPLETED'],['payment_session.expired','EXPIRED']]) {
   const payload={...dashboardSession,event,data:{...dashboardSession.data,status}};
   const h=harness({unknown:true});const result=await h.webhook(post(payload,{'x-callback-token':'token'}));
   assert.equal(result.status,200);assert.deepEqual(await result.json(),{received:true,ignored:true,reason:'unrelated_payment'});
   assert.equal(h.reads.length,1);assert.equal(h.http.length,0);assert.equal(h.rpc.length,0);assert.equal(h.updates.length,0);
   assert.equal(h.reads[0].provider_session_id,dashboardSession.data.id);
   assert.equal(h.reads[0].provider,'xendit_session_test');
   assert.equal(h.reads[0].provider_request_id,undefined);
   const unauth=harness({unknown:true});assert.equal((await unauth.webhook(post(payload,{}))).status,401);
   assert.equal(unauth.reads.length,0);
 }
});
test('v1 data.id for a real local session still requires canonical session and captured payment verification',async()=>{
 const payload={...dashboardSession,data:{...dashboardSession.data,id:sid}};
 const h=harness({state:'COMPLETED'});assert.equal((await h.webhook(post(payload,{'x-callback-token':'token'}))).status,200);
 assert.match(h.http[0].url,new RegExp(`/sessions/${sid}$`));assert.match(h.http[1].url,/\/v3\/payments\//);
 assert.equal(h.rpc.at(-1).args.p_payment_id,pid);
 const outage=harness({providerError:true});assert.equal((await outage.webhook(post(payload,{'x-callback-token':'token'}))).status,503);
 const database=harness({dbError:true,unknown:true});assert.equal((await database.webhook(post(payload,{'x-callback-token':'token'}))).status,503);
});
test('session ID aliases must be valid and agree; payment_request_id is never a fallback',async()=>{
 for(const data of [
   {payment_request_id:dashboardSession.data.payment_request_id},
   {id:dashboardSession.data.payment_request_id},
   {id:'../../sessions'},
   {id:sid,payment_session_id:'ps-000000000000000000000002'},
   {id:sid,payment_session_id:'invalid'},
 ]) {
   const h=harness({unknown:true});assert.equal((await h.webhook(post({...dashboardSession,data},{'x-callback-token':'token'}))).status,400);
   assert.equal(h.reads.length,0);assert.equal(h.http.length,0);assert.equal(h.rpc.length,0);
 }
});
test('cancel always verifies latest provider state, including a completed-payment race',async()=>{
 const h=harness({state:'COMPLETED'});assert.equal((await (await h.handler(post({action:'cancel',payment_id:uid}))).json()).status,'paid');
 assert.match(h.http[0].url,/\/cancel$/);assert.match(h.http[1].url,/\/sessions\/ps-/);
});
test('return bridge is navigation only and does not activate from forged success',async()=>{
 const h=harness();const response=await h.bridge(new Request(`https://example.test?payment_id=${uid}&outcome=success`));
 assert.equal(response.status,303);assert.match(response.headers.get('location'),/anotara-checkout:\/\/return/);assert.equal(h.rpc.length,0);
 assert.equal(returnTarget('http://localhost:5000/',env),'http://localhost:5000/');
 assert.equal(returnTarget('https://app.example.test/app',env),'https://app.example.test/app');
 assert.throws(()=>returnTarget('https://localhost.evil.test/',env));
 assert.throws(()=>returnTarget('javascript:alert(1)',env));
 assert.match(returnLocation('http://localhost:5000/',uid,'cancel',env),/#\/payment-return\?payment_id=/);
});

describe('Hosted Checkout actual SQL migrations',()=>{
 let db,backfilledHistory;const root=new URL('../',import.meta.url);
 const call=async(name,args=[]) => (await db.query(`SELECT public.${name}(${args.map((_,i)=>`$${i+1}`).join(',')}) AS value`,args)).rows[0].value;
 const asUser=async()=>{await db.exec('RESET ROLE');await db.query("SELECT set_config('request.jwt.claim.sub',$1,false)",[uid]);await db.exec('SET ROLE authenticated');};
 const record=async(p,status='ACTIVE',paymentId=null,sessionId=sid)=>{await db.exec('RESET ROLE; SET ROLE service_role');return call('anotara_record_checkout',[p.reference,sessionId,p.amount,'PHP',status,'https://dev.xen.to/test',p.expires_at,paymentId]);};
 before(async()=>{
   db=new PGlite();await db.exec(`CREATE ROLE anon;CREATE ROLE authenticated;CREATE ROLE service_role;
    CREATE SCHEMA auth;CREATE TABLE auth.users(id uuid PRIMARY KEY);
    CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$SELECT nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
    GRANT USAGE ON SCHEMA auth TO authenticated;GRANT EXECUTE ON FUNCTION auth.uid() TO authenticated;
    CREATE TABLE groups(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),created_by uuid,archived_at timestamptz,name text DEFAULT 'Test',created_at timestamptz DEFAULT now());
    CREATE TABLE trips(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),created_by uuid,status text);
    CREATE TABLE usage_events(user_id uuid,event_type text,created_at timestamptz DEFAULT now());
    CREATE TABLE group_members(group_id uuid,user_id uuid,status text);`);
   const baseline=await readFile(new URL('documentation/anotara_v1_actual_pre_v2_schema.sql',root),'utf8');
   for(const table of ['subscription_plans','subscriptions']) {await db.exec(baseline.match(new RegExp(`CREATE TABLE IF NOT EXISTS "public"\\."${table}" \\([\\s\\S]*?\\n\\);`))[0]);await db.exec(`ALTER TABLE ${table} ADD PRIMARY KEY(id)`);}
   await db.exec("ALTER TABLE subscriptions ADD UNIQUE(user_id);INSERT INTO subscription_plans(id,name,monthly_price,trip_pass_price) VALUES('free','Free',0,NULL),('plus','Plus',199,NULL),('trip_pass','Trip Pass',NULL,99)");
   await db.exec("UPDATE subscription_plans SET max_groups=CASE id WHEN 'plus' THEN 10 ELSE 1 END,max_active_trips=CASE id WHEN 'plus' THEN 5 ELSE 1 END,ai_generations_per_month=CASE id WHEN 'plus' THEN 20 WHEN 'trip_pass' THEN 5 ELSE 3 END");
   const quota=await readFile(new URL('migrations/20261127091612_subscription_quota_enforcement.sql',root),'utf8');await db.exec(quota.match(/CREATE OR REPLACE FUNCTION public\.anotara_entitlements_for\([\s\S]*?\$fn\$;/)[0]);await db.exec(quota.match(/CREATE OR REPLACE FUNCTION public\.anotara_ai_usage_window\([\s\S]*?\$fn\$;/)[0]);
   for(const migration of ['20261207120000_qrph_payments.sql','20261208000000_xendit_test_payments.sql','20261208120000_hosted_checkout.sql','20261208160000_subscription_plan_states.sql']) {
    if(migration==='20261208160000_subscription_plan_states.sql') {
     await db.query('INSERT INTO auth.users VALUES($1)',[uid]);
     await db.query("INSERT INTO subscriptions(user_id,plan_id,status,current_period_start,current_period_end,provider_subscription_id) VALUES($1,'plus','active','2021-01-01','2021-02-01','backfill-current')",[uid]);
     await db.query(`INSERT INTO payments(user_id,plan_id,amount,provider,provider_reference,qr_payload,status,expires_at,paid_at,plan_period_end,failure_reason) VALUES
       ($1,'trip_pass',99,'xendit_session_test','backfill-trip','','paid','2019-01-02','2019-01-01','2022-01-01',NULL),
       ($1,'plus',199,'xendit_session_test','backfill-plus','','paid','2020-01-02','2020-01-01','2020-02-01',NULL),
       ($1,'trip_pass',99,'xendit_session_test','backfill-late','','paid','2020-02-02','2020-02-01','2021-02-01','Late confirmation: newer purchase retained; review required'),
       ($1,'plus',199,'xendit_session_test','backfill-current','','paid','2021-01-02','2021-01-01','2021-02-01',NULL)`,[uid]);
    }
    await db.exec(await readFile(new URL(`migrations/${migration}`,root),'utf8'));
   }
   backfilledHistory=(await db.query('SELECT plan_history FROM subscriptions')).rows[0].plan_history;
 });
 beforeEach(async()=>{await db.exec(`RESET ROLE;TRUNCATE payments,subscriptions,groups,auth.users CASCADE;INSERT INTO auth.users VALUES('${uid}');INSERT INTO groups(created_by) VALUES('${uid}')`);await asUser();});
 after(()=>db.close());
 test('migration recovers earlier paid terms, truncates overlap and excludes review-only captures',()=>{
   assert.equal(backfilledHistory.length,2);
   assert.deepEqual(backfilledHistory.map(h=>h.plan_id),['trip_pass','plus']);
   assert.equal(new Date(backfilledHistory[0].period_end).toISOString(),'2020-01-01T00:00:00.000Z');
   assert.equal(backfilledHistory[0].scheduled_period_end,'2022-01-01T00:00:00+00:00');
 });
 test('new purchases use hosted method; pending retry and backend pricing are retained',async()=>{
   const p=await call('anotara_create_payment',['plus']);assert.equal(p.method,'hosted_checkout');assert.equal(p.amount,199);
   assert.equal((await call('anotara_create_payment',['plus'])).payment_id,p.payment_id);
   assert.equal((await record(p)).status,'pending');
 });
 test('cancel/expire cannot activate; verified later success activates exactly once',async()=>{
   const p=await call('anotara_create_payment',['trip_pass']);assert.equal(p.amount,99);
   assert.equal((await record(p,'CANCELED')).status,'cancelled');
   await assert.rejects(record(p,'COMPLETED'),/Verified capture required/);
   const paid=await record(p,'COMPLETED',pid);assert.equal(paid.status,'paid');
   assert.equal((await record(p,'COMPLETED',pid)).plan_period_end,paid.plan_period_end);
   assert.equal((await record(p,'EXPIRED')).status,'paid');
   await db.exec('RESET ROLE');assert.equal(Number((await db.query('SELECT extract(epoch from current_period_end-current_period_start) AS seconds FROM subscriptions')).rows[0].seconds),30*86400);
 });
 test('client cannot record a session and a capture cannot be reused on another payment',async()=>{
   await assert.rejects(call('anotara_record_checkout',[local.reference,sid,199,'PHP','COMPLETED','https://dev.xen.to/test',session.expires_at,pid]),/permission denied/);
   const first=await call('anotara_create_payment',['trip_pass']);await record(first,'COMPLETED',pid);
   await asUser();const second=await call('anotara_create_payment',['plus']);
   await assert.rejects(record(second,'COMPLETED',pid,'ps-000000000000000000000002'),/duplicate key/);
 });
 const setSubscription=async(plan,expired=false)=>{
  await db.exec('RESET ROLE');
  await db.query(`INSERT INTO subscriptions(user_id,plan_id,status,current_period_start,current_period_end)
   VALUES($1,$2,'active',now()-interval '10 days',now()+CASE WHEN $3 THEN interval '-1 day' ELSE interval '10 days' END)
   ON CONFLICT(user_id) DO UPDATE SET plan_id=excluded.plan_id,current_period_start=excluded.current_period_start,current_period_end=excluded.current_period_end`,[uid,plan,expired]);
  await asUser();
 };
 test('all five subscription states expose correct effective tier and renewal history',async()=>{
  let usage=await call('anotara_get_subscription_usage');assert.equal(usage.subscription_state,'free');assert.equal(usage.last_expired_plan_id,null);
  for(const plan of ['plus','trip_pass']) {
   await setSubscription(plan);usage=await call('anotara_get_subscription_usage');
   assert.equal(usage.subscription_state,`active_${plan}`);assert.equal(usage.plan_id,plan);
   await assert.rejects(call('anotara_create_payment',[plan]),/active until/);
   if(plan==='plus')await assert.rejects(call('anotara_create_payment',['trip_pass']),/active until/);
   await setSubscription(plan,true);usage=await call('anotara_get_subscription_usage');
   assert.equal(usage.subscription_state,`expired_${plan}`);assert.equal(usage.plan_id,'free');assert.equal(usage.last_expired_plan_id,plan);
   assert.equal(usage.groups.limit,1);assert.equal(usage.active_trips.limit,1);assert.equal(usage.ai_generations.limit,3);
   await db.exec('RESET ROLE; DELETE FROM subscriptions');await asUser();
  }
 });
 test('renewal uses normal server price, reuses pending reservation and starts validity on activation',async()=>{
  for(const plan of ['plus','trip_pass']) {
   await setSubscription(plan,true);
   const p=await call('anotara_create_payment',[plan]);assert.equal(p.amount,plan==='plus'?199:99);
   assert.equal((await call('anotara_create_payment',[plan])).payment_id,p.payment_id);
   assert.equal((await call('anotara_get_subscription_usage')).plan_id,'free');
   const paid=await record(p,'COMPLETED',pid);assert.equal(paid.status,'paid');
   await db.exec('RESET ROLE');const s=(await db.query("SELECT *,current_period_end=current_period_start+CASE WHEN plan_id='plus' THEN interval '1 month' ELSE interval '30 days' END AS correct FROM subscriptions")).rows[0];
   assert.equal(s.correct,true);assert.equal(s.plan_history.length,1);assert.ok(new Date(s.current_period_start)>new Date(Date.now()-10000));
   assert.equal((await record(p,'COMPLETED',pid)).plan_period_end,paid.plan_period_end);
   await db.exec('RESET ROLE; DELETE FROM payments; DELETE FROM subscriptions');await asUser();
  }
 });
 test('Trip Pass upgrade keeps current validity through failed/cancelled payments and replaces it only on success',async()=>{
  await setSubscription('trip_pass');
  const p=await call('anotara_create_payment',['plus']);
  await record(p,'CANCELED');await asUser();assert.equal((await call('anotara_get_subscription_usage')).plan_id,'trip_pass');
  const next=await call('anotara_create_payment',['plus']);
  await db.exec('RESET ROLE; SET ROLE service_role');await call('anotara_settle_payment',[next.reference,false,'declined']);
  await asUser();assert.equal((await call('anotara_get_subscription_usage')).plan_id,'trip_pass');
  const third=await call('anotara_create_payment',['plus']);await record(third,'COMPLETED',pid,'ps-000000000000000000000003');
  await db.exec('RESET ROLE');const s=(await db.query('SELECT * FROM subscriptions')).rows[0];
  assert.equal(s.plan_id,'plus');assert.equal(s.plan_history.length,1);assert.equal(s.plan_history[0].plan_id,'trip_pass');
  assert.equal(new Date(s.plan_history[0].period_end).getTime(),new Date(s.current_period_start).getTime());
  assert.ok(new Date(s.plan_history[0].scheduled_period_end)>new Date(s.current_period_start));
 });
 test('most recently expired paid term wins, independent of archive order; history cannot award entitlements',async()=>{
  await db.exec('RESET ROLE');
  await db.query(`INSERT INTO subscriptions(user_id,plan_id,status,current_period_start,current_period_end,plan_history)
   VALUES($1,'free','active',NULL,NULL,$2::jsonb)`,[uid,JSON.stringify([
    {plan_id:'trip_pass',period_start:'2020-01-01',period_end:'2020-01-31'},
    {plan_id:'plus',period_start:'2021-01-01',period_end:'2021-02-01'},
    {plan_id:'trip_pass',period_start:'2019-01-01',period_end:'2019-01-31'},
   ])]);
  await asUser();const usage=await call('anotara_get_subscription_usage');
  assert.equal(usage.last_expired_plan_id,'plus');assert.equal(usage.plan_id,'free');assert.equal(usage.ai_generations.limit,3);
  await assert.rejects(call('anotara_subscription_state_for',[uid]),/permission denied/);
  await assert.rejects(db.query("UPDATE subscriptions SET plan_history='[]' WHERE user_id=$1",[uid]),/permission denied/);
 });
 test('activation rechecks eligibility when a late capture races a now-active Plus subscription',async()=>{
  const p=await call('anotara_create_payment',['trip_pass']);await setSubscription('plus');
  const paid=await record(p,'COMPLETED',pid);assert.equal(paid.status,'paid');assert.match(paid.failure_reason,/active plan retained/);
  await db.exec('RESET ROLE');const s=(await db.query('SELECT * FROM subscriptions')).rows[0];
  assert.equal(s.plan_id,'plus');assert.equal(s.plan_history.length,0);
 });

});
