import test from 'node:test';
import assert from 'node:assert/strict';
import { createPaymentWebhookHandler, parseEvent, safeEqual } from './handler.mjs';

function setup({ secret = 'test-secret', rpcResult = { data: { status: 'paid' }, error: null } } = {}) {
  const calls = [];
  const handler = createPaymentWebhookHandler({
    env: { get: (name) => ({
      PAYMENT_WEBHOOK_SECRET: secret,
      SUPABASE_URL: 'https://test.supabase.co',
      SUPABASE_SERVICE_ROLE_KEY: 'service',
    })[name] },
    createClient: (_url, key) => {
      assert.equal(key, 'service');
      return { rpc: async (name, args) => { calls.push({ name, args }); return rpcResult; } };
    },
  });
  const send = (body, headers = { 'x-webhook-secret': 'test-secret' }) => handler(
    new Request('https://example.com/payment-webhook', {
      method: 'POST', headers, body: typeof body === 'string' ? body : JSON.stringify(body),
    }),
  );
  return { send, calls };
}

test('a paid event settles the payment as paid', async () => {
  const app = setup();
  const response = await app.send({ reference: 'SIM-ABC123', status: 'paid' });
  assert.equal(response.status, 200);
  assert.deepEqual(await response.json(), { received: true, status: 'paid' });
  assert.deepEqual(app.calls, [{ name: 'anotara_settle_payment',
    args: { p_reference: 'SIM-ABC123', p_paid: true, p_reason: null } }]);
});

test('a failed event passes the reason and does not mark it paid', async () => {
  const app = setup({ rpcResult: { data: { status: 'failed' }, error: null } });
  const response = await app.send({ reference: 'SIM-ABC123', status: 'failed', reason: 'Insufficient balance' });
  assert.equal(response.status, 200);
  assert.equal(app.calls[0].args.p_paid, false);
  assert.equal(app.calls[0].args.p_reason, 'Insufficient balance');
});

test('rejects a wrong or missing secret without touching the database', async () => {
  const app = setup();
  assert.equal((await app.send({ reference: 'SIM-ABC123', status: 'paid' }, {})).status, 401);
  assert.equal((await app.send({ reference: 'SIM-ABC123', status: 'paid' },
    { 'x-webhook-secret': 'wrong' })).status, 401);
  assert.equal(app.calls.length, 0);
});

test('refuses to run when no secret is configured', async () => {
  const app = setup({ secret: null });
  assert.equal((await app.send({ reference: 'SIM-ABC123', status: 'paid' })).status, 503);
});

test('rejects malformed events', async () => {
  const app = setup();
  assert.equal((await app.send('not json')).status, 400);
  assert.equal((await app.send({ reference: 'SIM-ABC123', status: 'maybe' })).status, 400);
  assert.equal(app.calls.length, 0);
});

test('unknown payment reference returns 404', async () => {
  const app = setup({ rpcResult: { data: null, error: { code: 'P0002' } } });
  assert.equal((await app.send({ reference: 'SIM-NOPE00', status: 'paid' })).status, 404);
});

test('helpers', () => {
  assert.equal(safeEqual('abc', 'abc'), true);
  assert.equal(safeEqual('abc', 'abd'), false);
  assert.equal(safeEqual('abc', 'abcd'), false);
  assert.equal(parseEvent([]), null);
  assert.deepEqual(parseEvent({ reference: 'SIM-1234', status: 'paid' }),
    { reference: 'SIM-1234', paid: true, reason: null });
});
