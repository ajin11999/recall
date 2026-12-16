import type { Context, Next } from 'hono';
import type { App } from './types';

const enc = new TextEncoder();

function b64urlEncode(data: ArrayBuffer | Uint8Array): string {
  const bytes = data instanceof Uint8Array ? data : new Uint8Array(data);
  let bin = '';
  for (const b of bytes) bin += String.fromCharCode(b);
  return btoa(bin).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

function b64urlDecode(s: string): Uint8Array {
  const b64 = s.replace(/-/g, '+').replace(/_/g, '/');
  const bin = atob(b64 + '='.repeat((4 - (b64.length % 4)) % 4));
  return Uint8Array.from(bin, (c) => c.charCodeAt(0));
}

function b64Decode(s: string): Uint8Array {
  return Uint8Array.from(atob(s), (c) => c.charCodeAt(0));
}

function timingSafeEqual(a: Uint8Array, b: Uint8Array): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a[i] ^ b[i];
  return diff === 0;
}

async function hmacKey(secret: string, usages: ('sign' | 'verify')[]): Promise<CryptoKey> {
  return crypto.subtle.importKey('raw', enc.encode(secret), { name: 'HMAC', hash: 'SHA-256' }, false, usages);
}

const TOKEN_TTL_SECONDS = 60 * 60 * 24 * 30; // 30 days

export async function createToken(secret: string): Promise<string> {
  if (!secret) throw new Error('SESSION_SECRET is not configured');
  const payload = b64urlEncode(enc.encode(JSON.stringify({ exp: Math.floor(Date.now() / 1000) + TOKEN_TTL_SECONDS })));
  const sig = await crypto.subtle.sign('HMAC', await hmacKey(secret, ['sign']), enc.encode(payload));
  return `${payload}.${b64urlEncode(sig)}`;
}

export async function verifyToken(secret: string, token: string): Promise<boolean> {
  if (!secret || !token) return false;
  const parts = token.split('.');
  if (parts.length !== 2) return false;
  try {
    const valid = await crypto.subtle.verify(
      'HMAC',
      await hmacKey(secret, ['verify']),
      b64urlDecode(parts[1]),
      enc.encode(parts[0])
    );
    if (!valid) return false;
    const payload = JSON.parse(new TextDecoder().decode(b64urlDecode(parts[0])));
    return typeof payload.exp === 'number' && payload.exp > Date.now() / 1000;
  } catch {
    return false;
  }
}

export async function verifyPassword(password: string, stored: string): Promise<boolean> {
  if (!password || !stored) return false;
  try {
    const parts = stored.split(':');
    if (parts.length !== 4) return false;
    const [scheme, iterStr, saltB64, hashB64] = parts;
    if (scheme !== 'pbkdf2' || !saltB64 || !hashB64) return false;
    const iterations = parseInt(iterStr, 10);
    if (!Number.isFinite(iterations) || iterations < 1) return false;
    const salt = b64Decode(saltB64);
    const expectedHash = b64Decode(hashB64);
    const key = await crypto.subtle.importKey('raw', enc.encode(password), 'PBKDF2', false, ['deriveBits']);
    const bits = await crypto.subtle.deriveBits(
      { name: 'PBKDF2', hash: 'SHA-256', salt, iterations },
      key,
      expectedHash.byteLength * 8
    );
    return timingSafeEqual(new Uint8Array(bits), expectedHash);
  } catch {
    return false;
  }
}

export async function authMiddleware(c: Context<App>, next: Next) {
  const header = c.req.header('Authorization') ?? '';
  let token = header.startsWith('Bearer ') ? header.slice(7).trim() : '';
  // Image widgets can't attach headers on every platform, so media GETs may pass the token as a query param.
  if (
    !token &&
    c.req.method === 'GET' &&
    (c.req.path.startsWith('/api/photos/') || c.req.path.startsWith('/api/manual-pages/'))
  ) {
    token = c.req.query('token') ?? '';
  }
  if (!token || !(await verifyToken(c.env.SESSION_SECRET, token))) {
    return c.json({ error: 'unauthorized' }, 401);
  }
  await next();
}
