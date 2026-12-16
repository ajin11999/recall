import { Hono } from 'hono';
import { z } from 'zod';
import { zValidator } from '@hono/zod-validator';
import type { App } from '../types';
import { normalizeImageContentType, parsePositiveIntId, validationHook } from '../utils';

const MAX_PHOTO_BYTES = 10 * 1024 * 1024; // 10 MB

/** Mounted at /api — handles both /items/:id/photos (upload/reorder) and /photos/:id (get/delete). */
export const photos = new Hono<App>()
  .post('/items/:id/photos', async (c) => {
    const itemId = parsePositiveIntId(c.req.param('id'));
    if (itemId === null) return c.json({ error: 'invalid item id' }, 400);
    const item = await c.env.DB.prepare('SELECT id FROM items WHERE id = ?').bind(itemId).first();
    if (!item) return c.json({ error: 'item not found' }, 404);

    const contentType = normalizeImageContentType(c.req.header('Content-Type'));
    if (!contentType) {
      return c.json({ error: 'body must be a valid raster image (JPEG, PNG, WebP, GIF, HEIC, AVIF)' }, 415);
    }
    // Buffer the body: R2 requires a known length for streams.
    const data = await c.req.arrayBuffer();
    if (data.byteLength === 0) return c.json({ error: 'empty body' }, 400);
    if (data.byteLength > MAX_PHOTO_BYTES) return c.json({ error: 'photo exceeds 10 MB limit' }, 413);

    const key = `items/${itemId}/${crypto.randomUUID()}`;
    await c.env.PHOTOS.put(key, data, { httpMetadata: { contentType } });
    try {
      const row = await c.env.DB.prepare(
        `INSERT INTO photos (item_id, r2_key, content_type, size, sort_order)
         VALUES (?, ?, ?, ?, (SELECT COALESCE(MAX(sort_order), -1) + 1 FROM photos WHERE item_id = ?))
         RETURNING id, item_id, content_type, size, created_at`
      )
        .bind(itemId, key, contentType, data.byteLength, itemId)
        .first();
      return c.json(row, 201);
    } catch (err) {
      await c.env.PHOTOS.delete(key);
      throw err;
    }
  })
  .put(
    '/items/:id/photos/reorder',
    zValidator('json', z.object({ photo_ids: z.array(z.number().int().positive()) }), validationHook),
    async (c) => {
      const itemId = parsePositiveIntId(c.req.param('id'));
      if (itemId === null) return c.json({ error: 'invalid item id' }, 400);
      const item = await c.env.DB.prepare('SELECT id FROM items WHERE id = ?').bind(itemId).first();
      if (!item) return c.json({ error: 'item not found' }, 404);

      const { photo_ids } = c.req.valid('json');
      if (photo_ids.length === 0) return c.json({ ok: true });

      const stmts = photo_ids.map((photoId, index) =>
        c.env.DB.prepare('UPDATE photos SET sort_order = ? WHERE id = ? AND item_id = ?').bind(index, photoId, itemId)
      );
      await c.env.DB.batch(stmts);
      return c.json({ ok: true });
    }
  )
  .get('/photos/:id', async (c) => {
    const id = parsePositiveIntId(c.req.param('id'));
    if (id === null) return c.json({ error: 'invalid photo id' }, 400);
    const row = await c.env.DB.prepare('SELECT r2_key, content_type FROM photos WHERE id = ?')
      .bind(id)
      .first<{ r2_key: string; content_type: string }>();
    if (!row) return c.json({ error: 'not found' }, 404);
    const object = await c.env.PHOTOS.get(row.r2_key);
    if (!object) return c.json({ error: 'object missing from storage' }, 404);
    return new Response(object.body, {
      headers: {
        'Content-Type': row.content_type,
        'Cache-Control': 'private, max-age=86400',
        'X-Content-Type-Options': 'nosniff',
        etag: object.httpEtag,
      },
    });
  })
  .delete('/photos/:id', async (c) => {
    const id = parsePositiveIntId(c.req.param('id'));
    if (id === null) return c.json({ error: 'invalid photo id' }, 400);
    const row = await c.env.DB.prepare('SELECT r2_key FROM photos WHERE id = ?').bind(id).first<{ r2_key: string }>();
    if (!row) return c.json({ error: 'not found' }, 404);
    await c.env.DB.prepare('DELETE FROM photos WHERE id = ?').bind(id).run();
    await c.env.PHOTOS.delete(row.r2_key);
    return c.json({ ok: true });
  });
