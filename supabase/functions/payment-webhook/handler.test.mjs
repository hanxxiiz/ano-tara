import test from 'node:test';
import assert from 'node:assert/strict';
import { createPaymentWebhookHandler, safeEqual } from './handler.mjs';
import { createPaymentsHandler } from '../payments/handler.mjs';
import { requireTest } from '../_shared/xendit.mjs';
const id = 'pr-00000000-0000-0000-0000-000000000001';
const env = { get: name => ({XENDIT_MODE:'test',XENDIT_SECRET_KEY:'xnd_development_fixture',XENDIT_WEBHOOK_TOKEN:'token',SUPABASE_SERVICE_ROLE_KEY:'service',SUPABASE_ANON_KEY:'anon'})[name] };
const canonical = {payment_request_id:id,reference_id:'ref',country:'PH',currency:'PHP',type:'PAY',channel_code:'QRPH',request_amount:199,status:'SUCCEEDED'};
function setup({overrideEnv=env, status='SUCCEEDED', rpcError=null, authError=false, providerError=false, lookupError=false, known=true, early=false, canonicalOverride={}}={}) {
 const calls=[]; const http=[]; const lookups=[]; const logs=[];
 const createClient=(_url,key) => ({from: table => {
 const filters={}; const query={select:()=>query,eq:(column,value)=>{filters[column]=value;return query;},maybeSingle:async()=>{
 lookups.push({table,...filters}); return {error:lookupError?{code:'unavailable'}:null,data:known && (!early || filters.provider_reference) ? {id:'local',provider_reference:canonicalOverride.reference_id ?? 'ref',provider_request_id:early?null:id}:null};}}; return query;
 },auth:{getUser:async()=>({data:{user:authError?null:{id:'user'}},error:authError})},
 rpc:async(name,args)=>{ calls.push({name,args,key});
 if (name==='anotara_create_payment') return {data:{payment_id:'local',reference:'ref',provider:'xendit_test',amount:199,expires_at:'2030-01-01T00:00:00Z',create_required:true}};
 if (name==='anotara_get_payment_status') return {data:{payment_id:'local',reference:'ref',provider:'xendit_test',provider_request_id:id,status:'pending',amount:199}};
 return {data:{status:status==='SUCCEEDED'?'paid':'pending'},error:rpcError}; }});
 const fetcher=async(url,options)=>{http.push({url,options}); return new Response(JSON.stringify(url.endsWith('/simulate')?{status:'PENDING'}:{...canonical,...canonicalOverride,status,...(status==='REQUIRES_ACTION'?{actions:[{type:'PRESENT_TO_CUSTOMER',descriptor:'QR_STRING',value:'unique-qr'}]}:{})}),{status:providerError?500:200});};
 return {calls,http,lookups,logs,webhook:createPaymentWebhookHandler({createClient,env:overrideEnv,fetcher,logger:{info:(...args)=>logs.push(args),error:(...args)=>logs.push(args)}}),payments:createPaymentsHandler({createClient,env:overrideEnv,fetcher})};
}
const post=(body,headers={})=>new Request('https://example.test',{method:'POST',headers,body:JSON.stringify(body)});
const event={event:'payment.capture',api_version:'v3',data:{payment_request_id:id,request_amount:1,status:'SUCCEEDED'}};
test('test guard rejects missing mode and live keys',()=>{
 assert.throws(()=>requireTest({get:()=>null}));
 assert.throws(()=>requireTest({get:n=>n==='XENDIT_MODE'?'test':'xnd_production_forbidden'}));
 assert.equal(safeEqual('abc','abcd'),false);
});
test('test guard accepts development keys without an underscore separator and rejects live mode',()=>{
 const config={XENDIT_MODE:'test',XENDIT_SECRET_KEY:'xnd_development0123456789fixture'};
 assert.equal(requireTest({get:n=>config[n]}),config.XENDIT_SECRET_KEY);
 assert.throws(()=>requireTest({get:n=>n==='XENDIT_MODE'?'live':config[n]}));
 assert.throws(()=>requireTest({get:n=>n==='XENDIT_MODE'?'test':'xnd_development'}));
 assert.throws(()=>requireTest({get:n=>n==='XENDIT_MODE'?'test':'xnd_development012345fixture '}));
});
test('webhook rejects missing/wrong tokens and old generic event format',async()=>{
 const app=setup(); assert.equal((await app.webhook(post(event))).status,401);
 assert.equal((await app.webhook(post(event,{'x-callback-token':'wrong'}))).status,401);
 assert.equal(app.http.length,0); assert.equal(app.calls.length,0);
});
test('capture uses provider GET amount, never body amount; DB failures request retry',async()=>{
 const app=setup(); assert.equal((await app.webhook(post(event,{'x-callback-token':'token'}))).status,200);
 assert.equal(app.calls[0].args.p_amount,199); assert.equal(app.calls[0].key,'service');
 const bad=setup({rpcError:{code:'22023'}}); assert.equal((await bad.webhook(post(event,{'x-callback-token':'token'}))).status,503);
});
test('pending canonical status cannot activate even when webhook claims capture',async()=>{
 const app=setup({status:'PENDING'}); await app.webhook(post(event,{'x-callback-token':'token'}));
 assert.equal(app.calls[0].args.p_status,'PENDING');
});
test('failure and expiry callbacks reconcile canonical status',async()=>{
 for(const [eventName,status] of [['payment.failure','FAILED'],['payment_request.expiry','EXPIRED']]){
 const app=setup({status}); assert.equal((await app.webhook(post({...event,event:eventName},{'x-callback-token':'token'}))).status,200);
 assert.equal(app.calls[0].args.p_status,status);
 }
});
test('removed in-app simulation endpoint rejects client requests',async()=>{
 const app=setup();
 assert.equal((await app.payments(post({action:'simulate',payment_id:'local'},{authorization:'Bearer jwt'}))).status,400);
 assert.equal(app.http.length,0);
});
test('unauthenticated users and provider outages cannot activate',async()=>{
 const app=setup({authError:true}); assert.equal((await app.payments(post({action:'create',plan_id:'plus'},{authorization:'Bearer jwt'}))).status,401);
 assert.equal(app.calls.length,0);
 const bad=setup({providerError:true}); assert.equal((await bad.webhook(post(event,{'x-callback-token':'token'}))).status,503); assert.equal(bad.calls.length,0);
});

const headers = { 'x-callback-token': 'token' };
const sample = { event: 'payment_request.expiry', api_version: 'v3', data: {
 payment_request_id: id, reference_id: 'dashboard-sample', country: 'ID', currency: 'IDR',
 channel_code: 'BRI_VIRTUAL_ACCOUNT', status: 'EXPIRED',
} };
test('authenticated unrelated dashboard sample is acknowledged without provider calls or writes', async () => {
 const app = setup({known:false, providerError:true});
 const response = await app.webhook(post(sample, headers));
 assert.equal(response.status,200);
 assert.deepEqual(await response.json(),{received:true,ignored:true,reason:'unrelated_payment'});
 assert.equal(app.http.length,0); assert.equal(app.calls.length,0);
 assert.equal(app.lookups[0].provider,'xendit_test');
});
test('unrelated events still require the correct callback token', async () => {
 const app=setup({known:false});
 for (const h of [{},{'x-callback-token':'wrong'}]) assert.equal((await app.webhook(post(sample,h))).status,401);
 assert.equal(app.lookups.length,0); assert.equal(app.http.length,0); assert.equal(app.calls.length,0);
});
test('unknown PHP QRPH events are ignored only after a successful lookup', async () => {
 const app=setup({known:false});
 assert.equal((await app.webhook(post(event,headers))).status,200);
 assert.equal(app.lookups.length,1); assert.equal(app.calls.length,0); assert.equal(app.http.length,0);
 const failure=setup({known:false,lookupError:true});
 assert.equal((await failure.webhook(post(sample,headers))).status,503);
 assert.equal(failure.logs[0][1].stage,'payment_lookup');
 assert.equal(failure.calls.length,0);
});
test('body country and channel cannot bypass verification for a known Anotara ID', async () => {
 const app=setup();
 assert.equal((await app.webhook(post(sample,headers))).status,200);
 assert.equal(app.http.length,1); assert.equal(app.calls[0].args.p_status,'SUCCEEDED');
 const outage=setup({providerError:true});
 assert.equal((await outage.webhook(post(sample,headers))).status,503);
 assert.equal(outage.logs[0][1].stage,'provider_verification');
 assert.equal(outage.logs[0][1].provider_status,500);
});
test('early callbacks match the reserved local reference and still verify canonically', async () => {
 const reference_id='ANOTARA-00000000-0000-0000-0000-000000000001';
 const app=setup({early:true,canonicalOverride:{reference_id}});
 assert.equal((await app.webhook(post({...event,data:{...event.data,reference_id}},headers))).status,200);
 assert.equal(app.lookups.length,2); assert.equal(app.http.length,1); assert.equal(app.calls.length,1);
 assert.equal(app.calls[0].args.p_reference,reference_id);
});
test('canonical channel/currency and identity mismatches never record or get ignored', async () => {
 for (const canonicalOverride of [{currency:'IDR'},{country:'ID'},{channel_code:'BRI_VIRTUAL_ACCOUNT'},{payment_request_id:'pr-00000000-0000-0000-0000-000000000002'}]) {
 const app=setup({canonicalOverride});
 assert.equal((await app.webhook(post(event,headers))).status,503);
 assert.equal(app.calls.length,0);
 }
});

test('both unrelated dashboard samples are ignored despite invalid provider configuration', async () => {
 for (const config of [
   { XENDIT_MODE:'test', XENDIT_SECRET_KEY:undefined },
   { XENDIT_MODE:'test', XENDIT_SECRET_KEY:'wrong-prefix' },
   { XENDIT_MODE:'live', XENDIT_SECRET_KEY:'xnd_production_forbidden' },
 ]) {
   const overrideEnv={get:name=>Object.hasOwn(config,name)?config[name]:env.get(name)};
   for (const payload of [sample,{...sample,event:'payment.capture',data:{...sample.data,channel_code:'CARDS',status:'SUCCEEDED'}}]) {
     const app=setup({known:false,overrideEnv});
     const response=await app.webhook(post(payload,headers));
     assert.equal(response.status,200);
     assert.equal((await response.json()).reason,'unrelated_payment');
     assert.equal(app.lookups.length,1); assert.equal(app.http.length,0); assert.equal(app.calls.length,0);
     const protectedApp=setup({known:false,overrideEnv});
     assert.equal((await protectedApp.webhook(post(payload,{}))).status,401);
   }
 }
});
test('known Anotara payments still fail closed on invalid provider configuration', async () => {
 const overrideEnv={get:name=>name==='XENDIT_SECRET_KEY'?'wrong-prefix':env.get(name)};
 const app=setup({overrideEnv});
 assert.equal((await app.webhook(post(event,headers))).status,503);
 assert.equal(app.logs[0][1].stage,'provider_configuration');
 assert.equal(app.http.length,0); assert.equal(app.calls.length,0);
});
