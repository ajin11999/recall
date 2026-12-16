import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { resolve, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { DatabaseSync } from 'node:sqlite';
import app from '../src/index.ts';
import type { Bindings } from '../src/types.ts';

const __dirname = dirname(fileURLToPath(import.meta.url));
const migrationsDir = resolve(__dirname, '../migrations');

/** Lightweight D1 adapter backed by in-memory SQLite for full HTTP route + SQL integration tests. */
function createTestDb(): D1Database {
  const sqlite = new DatabaseSync(':memory:');
  sqlite.exec('PRAGMA foreign_keys = ON;');

  const migrationFiles = [
    '0001_init.sql',
    '0002_photo_sort.sql',
    '0003_add_item_archived.sql',
    '0004_consumables_and_wishlist.sql',
    '0005_manuals.sql',
  ];
  for (const file of migrationFiles) {
    sqlite.exec(readFileSync(resolve(migrationsDir, file), 'utf8'));
  }

  class TestStmt {
    sql: string;
    params: unknown[];
    constructor(sql: string, params: unknown[] = []) {
      this.sql = sql;
      this.params = params;
    }
    bind(...values: unknown[]) {
      return new TestStmt(this.sql, values);
    }
    async all<T = Record<string, unknown>>() {
      const stmt = sqlite.prepare(this.sql);
      const rows = stmt.all(...(this.params as never[])) as T[];
      return { results: rows, success: true, meta: { changes: 0 } };
    }
    async first<T = Record<string, unknown>>() {
      const stmt = sqlite.prepare(this.sql);
      const row = stmt.get(...(this.params as never[])) as T | undefined;
      return row ?? null;
    }
    async run() {
      const stmt = sqlite.prepare(this.sql);
      const res = stmt.run(...(this.params as never[]));
      return { results: [], success: true, meta: { changes: Number(res.changes) } };
    }
  }

  return {
    prepare: (sql: string) => new TestStmt(sql),
    batch: async (stmts: TestStmt[]) => {
      const results = [];
      for (const s of stmts) {
        if (/^\s*(WITH|SELECT)\b/i.test(s.sql) || /\bRETURNING\b/i.test(s.sql)) {
          results.push(await s.all());
        } else {
          results.push(await s.run());
        }
      }
      return results;
    },
  } as unknown as D1Database;
}

function createTestR2(): R2Bucket {
  const store = new Map<string, { body: Uint8Array; contentType: string; etag: string }>();
  return {
    put: async (key: string, value: ArrayBuffer | Uint8Array, opts?: { httpMetadata?: { contentType?: string } }) => {
      const bytes = value instanceof Uint8Array ? new Uint8Array(value) : new Uint8Array(value);
      store.set(key, {
        body: bytes,
        contentType: opts?.httpMetadata?.contentType ?? 'application/octet-stream',
        etag: `"etag-${key}"`,
      });
    },
    get: async (key: string) => {
      const item = store.get(key);
      if (!item) return null;
      return {
        body: item.body,
        httpEtag: item.etag,
        arrayBuffer: async () => item.body.buffer.slice(item.body.byteOffset, item.body.byteOffset + item.body.byteLength),
      };
    },
    delete: async (keys: string | string[]) => {
      for (const k of Array.isArray(keys) ? keys : [keys]) store.delete(k);
    },
  } as unknown as R2Bucket;
}

async function createEnv(): Promise<Bindings> {
  const enc = new TextEncoder();
  const salt = new Uint8Array([1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16]);
  const key = await crypto.subtle.importKey('raw', enc.encode('test-pass'), 'PBKDF2', false, ['deriveBits']);
  const bits = await crypto.subtle.deriveBits({ name: 'PBKDF2', hash: 'SHA-256', salt, iterations: 1000 }, key, 256);
  const toB64 = (arr: Uint8Array) => btoa(String.fromCharCode(...arr));
  const passwordHash = `pbkdf2:1000:${toB64(salt)}:${toB64(new Uint8Array(bits))}`;

  return {
    DB: createTestDb(),
    PHOTOS: createTestR2(),
    SESSION_SECRET: 'integration-test-secret-key',
    PASSWORD_HASH: passwordHash,
  };
}

test('full end-to-end API flow: auth, locations, items, consumables, maintenance, manuals & stats', async () => {
  const env = await createEnv();

  // 1. Login
  const loginRes = await app.request(
    '/api/auth/login',
    {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ password: 'test-pass' }),
    },
    env
  );
  assert.equal(loginRes.status, 200);
  const { token } = (await loginRes.json()) as { token: string };
  assert.ok(token);

  const authHeaders = { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' };

  // 2. Reject invalid IDs with 400 (never 500)
  const badIdRes = await app.request('/api/items/not-a-number', { headers: authHeaders }, env);
  assert.equal(badIdRes.status, 400);

  // 3. Create nested locations & verify cycle guard
  const garageRes = await app.request(
    '/api/locations',
    { method: 'POST', headers: authHeaders, body: JSON.stringify({ name: 'Garage' }) },
    env
  );
  assert.equal(garageRes.status, 201);
  const garage = (await garageRes.json()) as { id: number };

  const shelfRes = await app.request(
    '/api/locations',
    { method: 'POST', headers: authHeaders, body: JSON.stringify({ name: 'Top Shelf', parent_id: garage.id }) },
    env
  );
  assert.equal(shelfRes.status, 201);
  const shelf = (await shelfRes.json()) as { id: number };

  const cycleRes = await app.request(
    `/api/locations/${garage.id}`,
    { method: 'PUT', headers: authHeaders, body: JSON.stringify({ parent_id: shelf.id }) },
    env
  );
  assert.equal(cycleRes.status, 400);

  // 4. Create item inside sub-location + test include_sublocations & True Recall search
  const itemRes = await app.request(
    '/api/items',
    {
      method: 'POST',
      headers: authHeaders,
      body: JSON.stringify({
        name: 'Cordless Drill',
        location_id: shelf.id,
        purchase_price: 120,
        quantity: 2,
        is_consumable: true,
        min_quantity: 1,
      }),
    },
    env
  );
  assert.equal(itemRes.status, 201);
  const drill = (await itemRes.json()) as { id: number; quantity: number };

  const subLocList = await app.request(
    `/api/items?location_id=${garage.id}&include_sublocations=true`,
    { headers: authHeaders },
    env
  );
  assert.equal(subLocList.status, 200);
  const subLocData = (await subLocList.json()) as { items: { id: number }[]; total: number };
  assert.equal(subLocData.total, 1);
  assert.equal(subLocData.items[0].id, drill.id);

  // True Recall search: "drill in garage" should match item in "Garage > Top Shelf"
  const trueRecall = await app.request(
    '/api/items?q=drill%20in%20garage&advanced=true',
    { headers: authHeaders },
    env
  );
  const trData = (await trueRecall.json()) as { total: number };
  assert.equal(trData.total, 1);

  // Atomic consume & restock
  const consumeRes = await app.request(
    `/api/items/${drill.id}/consume`,
    { method: 'POST', headers: authHeaders, body: JSON.stringify({ amount: 1 }) },
    env
  );
  assert.equal(((await consumeRes.json()) as { quantity: number }).quantity, 1);

  const restockRes = await app.request(
    `/api/items/${drill.id}/restock`,
    { method: 'POST', headers: authHeaders, body: JSON.stringify({ amount: 2 }) },
    env
  );
  assert.equal(((await restockRes.json()) as { quantity: number }).quantity, 3);

  // 5. Reject SVG upload, accept PNG upload
  const svgRes = await app.request(
    `/api/items/${drill.id}/photos`,
    {
      method: 'POST',
      headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'image/svg+xml' },
      body: new TextEncoder().encode('<svg/>'),
    },
    env
  );
  assert.equal(svgRes.status, 415);

  const pngRes = await app.request(
    `/api/items/${drill.id}/photos`,
    {
      method: 'POST',
      headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'image/png' },
      body: new Uint8Array([137, 80, 78, 71]),
    },
    env
  );
  assert.equal(pngRes.status, 201);

  // 6. Manuals CRUD + Page upload + Local OCR beautify + Linked item verification
  const manualRes = await app.request(
    '/api/manuals',
    {
      method: 'POST',
      headers: authHeaders,
      body: JSON.stringify({
        item_id: drill.id,
        title: 'Cordless Drill Manual',
        brand: 'Makita',
        model_number: 'DDF482',
        language: 'en',
        markdown_content: '# Quick Start\nInsert battery until it clicks.',
      }),
    },
    env
  );
  assert.equal(manualRes.status, 201);
  const manual = (await manualRes.json()) as { id: number; item_name: string };
  assert.equal(manual.item_name, 'Cordless Drill');

  // Upload manual page photo
  const pageRes = await app.request(
    `/api/manuals/${manual.id}/pages`,
    {
      method: 'POST',
      headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'image/jpeg' },
      body: new Uint8Array([255, 216, 255, 224]),
    },
    env
  );
  assert.equal(pageRes.status, 201);
  const page = (await pageRes.json()) as { id: number };

  // Fetch manual page via ?token= query param (used by Image widgets)
  const fetchPageRes = await app.request(`/api/manual-pages/${page.id}?token=${encodeURIComponent(token)}`, {}, env);
  assert.equal(fetchPageRes.status, 200);
  assert.equal(fetchPageRes.headers.get('X-Content-Type-Options'), 'nosniff');

  // Beautify raw OCR text via /process endpoint (local fallback without AI key)
  const procRes = await app.request(
    `/api/manuals/${manual.id}/process`,
    {
      method: 'POST',
      headers: authHeaders,
      body: JSON.stringify({
        mode: 'beautify_text',
        target_language: 'original',
        raw_text: 'SAFETY\nWARNING: Wear eye protection.\n1. Lock chuck before drilling.',
      }),
    },
    env
  );
  assert.equal(procRes.status, 200);
  const procData = (await procRes.json()) as { ai_provider: string; manual: { markdown_content: string } };
  assert.equal(procData.ai_provider, 'local');
  assert.match(procData.manual.markdown_content, /> \*\*WARNING:\*\* Wear eye protection\./);

  // Full-text search across manuals
  const searchManualRes = await app.request('/api/manuals?q=chuck', { headers: authHeaders }, env);
  const searchManualData = (await searchManualRes.json()) as { total: number; manuals: { id: number }[] };
  assert.equal(searchManualData.total, 1);
  assert.equal(searchManualData.manuals[0].id, manual.id);

  // Item detail now includes linked manuals
  const itemDetailRes = await app.request(`/api/items/${drill.id}`, { headers: authHeaders }, env);
  const itemDetail = (await itemDetailRes.json()) as { manuals: { id: number }[]; manual_count: number };
  assert.equal(itemDetail.manual_count, 1);
  assert.equal(itemDetail.manuals[0].id, manual.id);

  // 7. Stats & Capabilities endpoints
  const statsRes = await app.request('/api/stats', { headers: authHeaders }, env);
  assert.equal(statsRes.status, 200);
  const statsData = (await statsRes.json()) as { total_items: number; total_manuals: number; total_locations: number };
  assert.equal(statsData.total_items, 1);
  assert.equal(statsData.total_manuals, 1);
  assert.equal(statsData.total_locations, 2);

  const capsRes = await app.request('/api/capabilities', { headers: authHeaders }, env);
  assert.equal(capsRes.status, 200);
  const capsData = (await capsRes.json()) as { ai_provider: string; version: string };
  assert.equal(capsData.ai_provider, 'none');
  assert.equal(capsData.version, '2.0.0');
});
