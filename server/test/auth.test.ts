import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createToken, verifyToken, verifyPassword } from '../src/auth.ts';

test('auth token creation and verification', async () => {
  const secret = 'super-secret-key-12345';
  const token = await createToken(secret);
  assert.equal(typeof token, 'string');
  assert.equal(token.includes('.'), true);

  assert.equal(await verifyToken(secret, token), true);
  assert.equal(await verifyToken('wrong-secret', token), false);
  assert.equal(await verifyToken(secret, token + 'tampered'), false);
  assert.equal(await verifyToken(secret, 'not-a-token'), false);
  assert.equal(await verifyToken('', token), false);
  assert.equal(await verifyToken(secret, ''), false);
});

test('auth verifyPassword handles valid and malformed PBKDF2 hashes safely', async () => {
  const enc = new TextEncoder();
  const password = 'mySecretPassword!';
  const salt = crypto.getRandomValues(new Uint8Array(16));
  const iterations = 1000;
  const key = await crypto.subtle.importKey('raw', enc.encode(password), 'PBKDF2', false, ['deriveBits']);
  const bits = await crypto.subtle.deriveBits({ name: 'PBKDF2', hash: 'SHA-256', salt, iterations }, key, 256);

  let saltBin = '';
  for (const b of salt) saltBin += String.fromCharCode(b);
  const saltB64 = btoa(saltBin);

  let hashBin = '';
  for (const b of new Uint8Array(bits)) hashBin += String.fromCharCode(b);
  const hashB64 = btoa(hashBin);

  const stored = `pbkdf2:${iterations}:${saltB64}:${hashB64}`;

  assert.equal(await verifyPassword('mySecretPassword!', stored), true);
  assert.equal(await verifyPassword('wrongPassword', stored), false);
  assert.equal(await verifyPassword('', stored), false);
  assert.equal(await verifyPassword('mySecretPassword!', ''), false);
  assert.equal(await verifyPassword('mySecretPassword!', 'invalid:format'), false);
  assert.equal(await verifyPassword('mySecretPassword!', 'pbkdf2:-1:salt:hash'), false);
  assert.equal(await verifyPassword('mySecretPassword!', 'pbkdf2:1000:!!!not-base64!!!:!!!'), false);
});
