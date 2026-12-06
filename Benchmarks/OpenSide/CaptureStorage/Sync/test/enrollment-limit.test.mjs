import { strict as assert } from 'node:assert';
import { test } from 'node:test';
import { limitPerMinute } from '../enrollment-limit.mjs';

function attempt(limit, forwardedAddress = '') {
  const result = { status: 200 };
  const res = {
    set(name, value) { result[name] = value; return this; },
    status(code) { result.status = code; return this; },
    json(body) { result.body = body; return this; },
  };
  limit({ headers: { 'x-forwarded-for': forwardedAddress } }, res, () => {});
  return result;
}

test('a burst is bounded across callers and retries can proceed after refill', () => {
  let now = 0;
  const limit = limitPerMinute(12, () => now);
  for (let i = 0; i < 12; i++) assert.equal(attempt(limit, String(i)).status, 200);
  assert.deepEqual(attempt(limit, 'new client'), {
    status: 429, 'Retry-After': '5', body: { error: 'rate_limited' },
  });
  now = 4999;
  assert.equal(attempt(limit)['Retry-After'], '1');
  now = 5000;
  assert.equal(attempt(limit).status, 200);
  assert.equal(attempt(limit).status, 429);
});

test('idle time restores at most one burst and each route has its own capacity', () => {
  let now = 0;
  const challenge = limitPerMinute(30, () => now);
  const enroll = limitPerMinute(12, () => now);
  for (let i = 0; i < 30; i++) assert.equal(attempt(challenge).status, 200);
  assert.equal(attempt(challenge).status, 429);
  assert.equal(attempt(enroll).status, 200);
  now = 600_000;
  for (let i = 0; i < 30; i++) assert.equal(attempt(challenge).status, 200);
  assert.equal(attempt(challenge)['Retry-After'], '2');
});
