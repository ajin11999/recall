import { Hono } from 'hono';
import { z } from 'zod';
import { zValidator } from '@hono/zod-validator';
import type { App } from '../types';
import { parsePositiveIntId, validationHook } from '../utils';

const isoDate = z.string().regex(/^\d{4}-\d{2}-\d{2}$/, 'expected YYYY-MM-DD');

const scheduleSchema = z.object({
  name: z.string().trim().min(1),
  notes: z.string().nullable().optional(),
  interval_days: z.number().int().min(1),
  next_due_date: isoDate.optional(),
});

const completeSchema = z.object({
  completed_at: isoDate.optional(),
  notes: z.string().nullable().optional(),
  cost: z.number().min(0).nullable().optional(),
});

/** Mounted at /api — handles /items/:id/maintenance and /maintenance/*. */
export const maintenance = new Hono<App>()
  .get('/items/:id/maintenance', async (c) => {
    const itemId = parsePositiveIntId(c.req.param('id'));
    if (itemId === null) return c.json({ error: 'invalid item id' }, 400);
    const { results } = await c.env.DB.prepare(
      'SELECT * FROM maintenance_schedules WHERE item_id = ? ORDER BY next_due_date'
    )
      .bind(itemId)
      .all();
    return c.json(results);
  })
  .post('/items/:id/maintenance', zValidator('json', scheduleSchema, validationHook), async (c) => {
    const itemId = parsePositiveIntId(c.req.param('id'));
    if (itemId === null) return c.json({ error: 'invalid item id' }, 400);
    const item = await c.env.DB.prepare('SELECT id FROM items WHERE id = ?').bind(itemId).first();
    if (!item) return c.json({ error: 'item not found' }, 404);
    const b = c.req.valid('json');
    const row = await c.env.DB.prepare(
      `INSERT INTO maintenance_schedules (item_id, name, notes, interval_days, next_due_date)
       VALUES (?, ?, ?, ?, COALESCE(?, date('now', '+' || ? || ' days'))) RETURNING *`
    )
      .bind(itemId, b.name, b.notes ?? null, b.interval_days, b.next_due_date ?? null, b.interval_days)
      .first();
    return c.json(row, 201);
  })
  .put('/maintenance/:id', zValidator('json', scheduleSchema.partial(), validationHook), async (c) => {
    const id = parsePositiveIntId(c.req.param('id'));
    if (id === null) return c.json({ error: 'invalid schedule id' }, 400);
    const b = c.req.valid('json');
    const existing = await c.env.DB.prepare('SELECT * FROM maintenance_schedules WHERE id = ?')
      .bind(id)
      .first<Record<string, unknown>>();
    if (!existing) return c.json({ error: 'not found' }, 404);
    const row = await c.env.DB.prepare(
      'UPDATE maintenance_schedules SET name = ?, notes = ?, interval_days = ?, next_due_date = ? WHERE id = ? RETURNING *'
    )
      .bind(
        b.name ?? existing.name,
        b.notes !== undefined ? b.notes : existing.notes,
        b.interval_days ?? existing.interval_days,
        b.next_due_date ?? existing.next_due_date,
        id
      )
      .first();
    return c.json(row);
  })
  .delete('/maintenance/:id', async (c) => {
    const id = parsePositiveIntId(c.req.param('id'));
    if (id === null) return c.json({ error: 'invalid schedule id' }, 400);
    const { meta } = await c.env.DB.prepare('DELETE FROM maintenance_schedules WHERE id = ?').bind(id).run();
    if (meta.changes === 0) return c.json({ error: 'not found' }, 404);
    return c.json({ ok: true });
  })
  .post('/maintenance/:id/complete', zValidator('json', completeSchema, validationHook), async (c) => {
    const id = parsePositiveIntId(c.req.param('id'));
    if (id === null) return c.json({ error: 'invalid schedule id' }, 400);
    const schedule = await c.env.DB.prepare('SELECT * FROM maintenance_schedules WHERE id = ?')
      .bind(id)
      .first<{ interval_days: number }>();
    if (!schedule) return c.json({ error: 'not found' }, 404);
    const b = c.req.valid('json');
    const completedAt = b.completed_at ?? new Date().toISOString().slice(0, 10);
    await c.env.DB.batch([
      c.env.DB.prepare('INSERT INTO maintenance_logs (schedule_id, completed_at, notes, cost) VALUES (?, ?, ?, ?)').bind(
        id,
        completedAt,
        b.notes ?? null,
        b.cost ?? null
      ),
      c.env.DB.prepare(
        "UPDATE maintenance_schedules SET next_due_date = date(?, '+' || interval_days || ' days') WHERE id = ?"
      ).bind(completedAt, id),
    ]);
    const row = await c.env.DB.prepare('SELECT * FROM maintenance_schedules WHERE id = ?').bind(id).first();
    return c.json(row);
  })
  .get('/maintenance/:id/logs', async (c) => {
    const id = parsePositiveIntId(c.req.param('id'));
    if (id === null) return c.json({ error: 'invalid schedule id' }, 400);
    const schedule = await c.env.DB.prepare('SELECT id FROM maintenance_schedules WHERE id = ?').bind(id).first();
    if (!schedule) return c.json({ error: 'not found' }, 404);
    const { results } = await c.env.DB.prepare(
      'SELECT * FROM maintenance_logs WHERE schedule_id = ? ORDER BY completed_at DESC, id DESC'
    )
      .bind(id)
      .all();
    return c.json(results);
  })
  .delete('/maintenance-logs/:id', async (c) => {
    const id = parsePositiveIntId(c.req.param('id'));
    if (id === null) return c.json({ error: 'invalid log id' }, 400);
    const { meta } = await c.env.DB.prepare('DELETE FROM maintenance_logs WHERE id = ?').bind(id).run();
    if (meta.changes === 0) return c.json({ error: 'not found' }, 404);
    return c.json({ ok: true });
  })
  .get('/maintenance-upcoming', async (c) => {
    const days = Math.min(365, Math.max(1, Number(c.req.query('days') ?? 60) || 60));
    const { results } = await c.env.DB.prepare(
      `SELECT ms.*,
              i.name AS item_name,
              i.location_id AS item_location_id,
              (SELECT p.id FROM photos p WHERE p.item_id = i.id ORDER BY p.sort_order ASC, p.id ASC LIMIT 1) AS item_cover_photo_id
       FROM maintenance_schedules ms
       JOIN items i ON i.id = ms.item_id
       WHERE ms.next_due_date <= date('now', '+' || ? || ' days')
         AND i.is_archived = 0
         AND i.is_wishlist = 0
       ORDER BY ms.next_due_date ASC, ms.id ASC`
    )
      .bind(days)
      .all();
    return c.json(results);
  });
