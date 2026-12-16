import { Hono } from 'hono';
import { z } from 'zod';
import { zValidator } from '@hono/zod-validator';
import type { App } from '../types';
import { parsePositiveIntId, validationHook } from '../utils';

const locationSchema = z.object({
  name: z.string().trim().min(1),
  parent_id: z.number().int().positive().nullable().optional(),
  description: z.string().nullable().optional(),
});

export const locations = new Hono<App>()
  .get('/', async (c) => {
    const { results } = await c.env.DB.prepare(
      `SELECT l.*,
         (SELECT COUNT(*) FROM items i WHERE i.location_id = l.id AND i.is_archived = 0 AND i.is_wishlist = 0) AS item_count
       FROM locations l ORDER BY LOWER(l.name)`
    ).all();
    return c.json(results);
  })
  .post('/', zValidator('json', locationSchema, validationHook), async (c) => {
    const body = c.req.valid('json');
    if (body.parent_id != null) {
      const parent = await c.env.DB.prepare('SELECT id FROM locations WHERE id = ?').bind(body.parent_id).first();
      if (!parent) return c.json({ error: 'parent location not found' }, 400);
    }
    const row = await c.env.DB.prepare(
      'INSERT INTO locations (name, parent_id, description) VALUES (?, ?, ?) RETURNING *'
    )
      .bind(body.name, body.parent_id ?? null, body.description ?? null)
      .first();
    return c.json(row, 201);
  })
  .put('/:id', zValidator('json', locationSchema.partial(), validationHook), async (c) => {
    const id = parsePositiveIntId(c.req.param('id'));
    if (id === null) return c.json({ error: 'invalid location id' }, 400);
    const body = c.req.valid('json');
    const existing = await c.env.DB.prepare('SELECT * FROM locations WHERE id = ?')
      .bind(id)
      .first<Record<string, unknown>>();
    if (!existing) return c.json({ error: 'not found' }, 404);
    if (body.parent_id !== undefined && body.parent_id !== null) {
      if (body.parent_id === id) {
        return c.json({ error: 'location cannot be its own parent' }, 400);
      }
      const directParent = await c.env.DB.prepare('SELECT id FROM locations WHERE id = ?')
        .bind(body.parent_id)
        .first();
      if (!directParent) {
        return c.json({ error: 'parent location not found' }, 400);
      }
      let currId: number | null = body.parent_id;
      const seen = new Set<number>();
      while (currId !== null) {
        if (currId === id) {
          return c.json({ error: 'cannot set location parent to its own descendant' }, 400);
        }
        if (seen.has(currId)) break;
        seen.add(currId);
        const parentRow: { parent_id: number | null } | null = await c.env.DB.prepare(
          'SELECT parent_id FROM locations WHERE id = ?'
        )
          .bind(currId)
          .first<{ parent_id: number | null }>();
        currId = parentRow?.parent_id ?? null;
      }
    }
    const row = await c.env.DB.prepare(
      'UPDATE locations SET name = ?, parent_id = ?, description = ? WHERE id = ? RETURNING *'
    )
      .bind(
        body.name ?? existing.name,
        body.parent_id !== undefined ? body.parent_id : existing.parent_id,
        body.description !== undefined ? body.description : existing.description,
        id
      )
      .first();
    return c.json(row);
  })
  .delete('/:id', async (c) => {
    const id = parsePositiveIntId(c.req.param('id'));
    if (id === null) return c.json({ error: 'invalid location id' }, 400);
    const { meta } = await c.env.DB.prepare('DELETE FROM locations WHERE id = ?').bind(id).run();
    if (meta.changes === 0) return c.json({ error: 'not found' }, 404);
    return c.json({ ok: true });
  });
