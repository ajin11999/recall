import { Hono } from 'hono';
import { z } from 'zod';
import { zValidator } from '@hono/zod-validator';
import type { App, Bindings } from '../types';
import { parseAdvancedSearchQuery, parseLabelIds } from '../search';
import { deleteR2Keys, parsePositiveIntId, validationHook } from '../utils';

const itemSchema = z.object({
  name: z.string().trim().min(1),
  description: z.string().nullable().optional(),
  quantity: z.number().int().min(0).optional(),
  location_id: z.number().int().positive().nullable().optional(),
  serial_number: z.string().nullable().optional(),
  purchase_price: z.number().min(0).nullable().optional(),
  purchase_date: z.string().nullable().optional(),
  purchased_from: z.string().nullable().optional(),
  warranty_until: z.string().nullable().optional(),
  notes: z.string().nullable().optional(),
  label_ids: z.array(z.number().int().positive()).optional(),
  is_archived: z.boolean().optional(),
  is_consumable: z.boolean().optional(),
  min_quantity: z.number().int().min(0).optional(),
  is_wishlist: z.boolean().optional(),
});

async function getItemDetail(db: Bindings['DB'], id: number) {
  const [item, labels, photos, schedules, manuals] = await db.batch([
    db.prepare('SELECT * FROM items WHERE id = ?').bind(id),
    db
      .prepare(
        'SELECT l.* FROM labels l JOIN item_labels il ON il.label_id = l.id WHERE il.item_id = ? ORDER BY l.name'
      )
      .bind(id),
    db
      .prepare('SELECT id, item_id, content_type, size, created_at FROM photos WHERE item_id = ? ORDER BY sort_order ASC, id ASC')
      .bind(id),
    db.prepare('SELECT * FROM maintenance_schedules WHERE item_id = ? ORDER BY next_due_date').bind(id),
    db
      .prepare(
        `SELECT m.id, m.item_id, m.title, m.brand, m.model_number, m.summary, m.language, m.source_language,
                m.created_at, m.updated_at,
                (SELECT mp.id FROM manual_pages mp WHERE mp.manual_id = m.id ORDER BY mp.sort_order ASC, mp.id ASC LIMIT 1) AS cover_page_id,
                (SELECT COUNT(*) FROM manual_pages mp WHERE mp.manual_id = m.id) AS page_count
         FROM manuals m WHERE m.item_id = ? ORDER BY m.updated_at DESC`
      )
      .bind(id),
  ]);
  const row = item.results[0];
  if (!row) return null;
  return {
    ...row,
    cover_photo_id: (photos.results[0] as { id: number } | undefined)?.id ?? null,
    labels: labels.results,
    photos: photos.results,
    maintenance_schedules: schedules.results,
    manuals: manuals.results,
    manual_count: manuals.results.length,
  };
}

async function replaceLabels(db: Bindings['DB'], itemId: number, labelIds: number[]) {
  const stmts = [db.prepare('DELETE FROM item_labels WHERE item_id = ?').bind(itemId)];
  for (const labelId of labelIds) {
    stmts.push(
      db.prepare('INSERT OR IGNORE INTO item_labels (item_id, label_id) VALUES (?, ?)').bind(itemId, labelId)
    );
  }
  await db.batch(stmts);
}

export function calcMarkBoughtQuantity(requestedQty: number | undefined, existingQty: number): number {
  const currentQty = Number(existingQty);
  return requestedQty ?? (currentQty > 0 ? currentQty : 1);
}

const SORT_MAP: Record<string, string> = {
  updated_desc: 'i.updated_at DESC, i.id DESC',
  newest: 'i.created_at DESC, i.id DESC',
  name_asc: 'LOWER(i.name) ASC, i.id ASC',
  name_desc: 'LOWER(i.name) DESC, i.id DESC',
  price_desc: 'COALESCE(i.purchase_price, -1) DESC, LOWER(i.name) ASC',
  quantity_asc: 'i.quantity ASC, LOWER(i.name) ASC',
};

export const items = new Hono<App>()
  .get('/', async (c) => {
    const q = c.req.query('q') ?? null;
    const locationId = parsePositiveIntId(c.req.query('location_id'));
    const includeSublocations = c.req.query('include_sublocations') === 'true';
    const labelId = parsePositiveIntId(c.req.query('label_id'));
    const isAdvanced = c.req.query('advanced') === 'true';
    const includeArchived = c.req.query('include_archived') === 'true';
    const isWishlistParam = c.req.query('is_wishlist');
    const isConsumableParam = c.req.query('is_consumable');
    const isLowStockParam = c.req.query('low_stock') === 'true';
    const hasManualParam = c.req.query('has_manual') === 'true';
    const sortKey = c.req.query('sort') ?? 'updated_desc';
    const orderBy = SORT_MAP[sortKey] ?? SORT_MAP.updated_desc;
    const page = Math.max(1, Number(c.req.query('page') ?? 1) || 1);
    const perPage = Math.min(100, Math.max(1, Number(c.req.query('per_page') ?? 50) || 50));

    const where: string[] = [];
    const params: unknown[] = [];
    const ctes: string[] = [];
    const cteParams: unknown[] = [];

    if (!includeArchived) {
      where.push('i.is_archived = 0');
    }

    if (isWishlistParam === 'true') {
      where.push('i.is_wishlist = 1');
    } else if (isWishlistParam === 'false' || isWishlistParam === undefined || isWishlistParam === null) {
      where.push('i.is_wishlist = 0');
    }
    // If isWishlistParam === 'all', we don't filter by is_wishlist

    if (isConsumableParam === 'true') {
      where.push('i.is_consumable = 1');
    } else if (isConsumableParam === 'false') {
      where.push('i.is_consumable = 0');
    }

    if (isLowStockParam) {
      where.push('i.is_consumable = 1 AND i.quantity <= i.min_quantity AND i.is_wishlist = 0');
    }

    if (hasManualParam) {
      where.push('EXISTS (SELECT 1 FROM manuals m WHERE m.item_id = i.id)');
    }

    if (q && q.trim().length > 0) {
      let words: string[];
      if (isAdvanced) {
        const parsed = parseAdvancedSearchQuery(q);
        words = parsed.words;

        for (const tag of parsed.tags) {
          where.push(
            'EXISTS (SELECT 1 FROM item_labels il JOIN labels l ON l.id = il.label_id WHERE il.item_id = i.id AND LOWER(l.name) = ?)'
          );
          params.push(tag);
        }

        if (parsed.locationQuery) {
          ctes.push(`LocationAncestors(location_id, ancestor_id, ancestor_name, depth) AS (
            SELECT id, id, name, 0 FROM locations
            UNION ALL
            SELECT la.location_id, p.id, p.name, la.depth + 1
            FROM LocationAncestors la
            JOIN locations c ON la.ancestor_id = c.id
            JOIN locations p ON c.parent_id = p.id
            WHERE la.depth < 20
          )`);
          where.push(`EXISTS (
            SELECT 1 FROM LocationAncestors la
            WHERE la.location_id = i.location_id
              AND LOWER(la.ancestor_name) LIKE ?
          )`);
          params.push(`%${parsed.locationQuery.toLowerCase()}%`);
        }
      } else {
        words = q.trim().split(/\s+/).filter(Boolean);
      }

      for (const word of words) {
        where.push(
          `(LOWER(i.name) LIKE ? OR LOWER(COALESCE(i.description, '')) LIKE ? OR LOWER(COALESCE(i.serial_number, '')) LIKE ? OR LOWER(COALESCE(i.purchased_from, '')) LIKE ? OR LOWER(COALESCE(i.notes, '')) LIKE ?)`
        );
        const like = `%${word.toLowerCase()}%`;
        params.push(like, like, like, like, like);
      }
    }

    if (locationId !== null) {
      if (includeSublocations) {
        ctes.push(`LocationDescendants(id, depth) AS (
          SELECT id, 0 FROM locations WHERE id = ?
          UNION ALL
          SELECT l.id, ld.depth + 1
          FROM locations l
          JOIN LocationDescendants ld ON l.parent_id = ld.id
          WHERE ld.depth < 20
        )`);
        cteParams.push(locationId);
        where.push('i.location_id IN (SELECT id FROM LocationDescendants)');
      } else {
        where.push('i.location_id = ?');
        params.push(locationId);
      }
    }

    if (labelId !== null) {
      where.push('EXISTS (SELECT 1 FROM item_labels il WHERE il.item_id = i.id AND il.label_id = ?)');
      params.push(labelId);
    }

    const withClause = ctes.length ? `WITH RECURSIVE ${ctes.join(', ')}` : '';
    const whereSql = where.length ? `WHERE ${where.join(' AND ')}` : '';
    const allParams = [...cteParams, ...params];

    const [list, count] = await c.env.DB.batch([
      c.env.DB.prepare(
        `${withClause} SELECT i.*,
           (SELECT p.id FROM photos p WHERE p.item_id = i.id ORDER BY p.sort_order ASC, p.id ASC LIMIT 1) AS cover_photo_id,
           (SELECT GROUP_CONCAT(il.label_id) FROM item_labels il WHERE il.item_id = i.id) AS label_ids,
           (SELECT COUNT(*) FROM manuals m WHERE m.item_id = i.id) AS manual_count
         FROM items i ${whereSql}
         ORDER BY ${orderBy}
         LIMIT ? OFFSET ?`
      ).bind(...allParams, perPage, (page - 1) * perPage),
      c.env.DB.prepare(`${withClause} SELECT COUNT(*) AS n FROM items i ${whereSql}`).bind(...allParams),
    ]);

    const itemsOut = (list.results as Record<string, unknown>[]).map((r) => ({
      ...r,
      label_ids: parseLabelIds(r.label_ids),
    }));
    return c.json({
      items: itemsOut,
      page,
      per_page: perPage,
      total: (count.results[0] as { n: number }).n,
    });
  })
  .put(
    '/bulk-move',
    zValidator(
      'json',
      z.object({
        item_ids: z.array(z.number().int().positive()).max(500),
        location_id: z.number().int().positive().nullable(),
      }),
      validationHook
    ),
    async (c) => {
      const { item_ids, location_id } = c.req.valid('json');
      if (item_ids.length === 0) return c.json({ ok: true, updated: 0 });

      if (location_id !== null) {
        const loc = await c.env.DB.prepare('SELECT id FROM locations WHERE id = ?').bind(location_id).first();
        if (!loc) return c.json({ error: 'target location not found' }, 400);
      }

      // Chunk to stay safely below D1's 100 bind-parameter limit per statement
      const stmts: D1PreparedStatement[] = [];
      const chunkSize = 50;
      for (let i = 0; i < item_ids.length; i += chunkSize) {
        const chunk = item_ids.slice(i, i + chunkSize);
        const placeholders = chunk.map(() => '?').join(',');
        stmts.push(
          c.env.DB.prepare(
            `UPDATE items SET location_id = ?, updated_at = datetime('now') WHERE id IN (${placeholders})`
          ).bind(location_id, ...chunk)
        );
      }
      await c.env.DB.batch(stmts);
      return c.json({ ok: true, updated: item_ids.length });
    }
  )
  .put(
    '/bulk-archive',
    zValidator(
      'json',
      z.object({
        item_ids: z.array(z.number().int().positive()).max(500),
        is_archived: z.boolean(),
      }),
      validationHook
    ),
    async (c) => {
      const { item_ids, is_archived } = c.req.valid('json');
      if (item_ids.length === 0) return c.json({ ok: true, updated: 0 });

      const stmts: D1PreparedStatement[] = [];
      const chunkSize = 50;
      for (let i = 0; i < item_ids.length; i += chunkSize) {
        const chunk = item_ids.slice(i, i + chunkSize);
        const placeholders = chunk.map(() => '?').join(',');
        stmts.push(
          c.env.DB.prepare(
            `UPDATE items SET is_archived = ?, updated_at = datetime('now') WHERE id IN (${placeholders})`
          ).bind(is_archived ? 1 : 0, ...chunk)
        );
      }
      await c.env.DB.batch(stmts);
      return c.json({ ok: true, updated: item_ids.length });
    }
  )
  .get('/:id', async (c) => {
    const id = parsePositiveIntId(c.req.param('id'));
    if (id === null) return c.json({ error: 'invalid item id' }, 400);
    const detail = await getItemDetail(c.env.DB, id);
    if (!detail) return c.json({ error: 'not found' }, 404);
    return c.json(detail);
  })
  .post('/', zValidator('json', itemSchema, validationHook), async (c) => {
    const b = c.req.valid('json');
    if (b.location_id != null) {
      const loc = await c.env.DB.prepare('SELECT id FROM locations WHERE id = ?').bind(b.location_id).first();
      if (!loc) return c.json({ error: 'location not found' }, 400);
    }
    const row = await c.env.DB.prepare(
      `INSERT INTO items (name, description, quantity, location_id, serial_number, purchase_price,
                          purchase_date, purchased_from, warranty_until, notes, is_consumable, min_quantity, is_wishlist, is_archived)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?) RETURNING id`
    )
      .bind(
        b.name,
        b.description ?? null,
        b.quantity ?? 1,
        b.location_id ?? null,
        b.serial_number ?? null,
        b.purchase_price ?? null,
        b.purchase_date ?? null,
        b.purchased_from ?? null,
        b.warranty_until ?? null,
        b.notes ?? null,
        b.is_consumable ? 1 : 0,
        b.min_quantity ?? 0,
        b.is_wishlist ? 1 : 0,
        b.is_archived ? 1 : 0
      )
      .first<{ id: number }>();
    if (b.label_ids?.length) await replaceLabels(c.env.DB, row!.id, b.label_ids);
    return c.json(await getItemDetail(c.env.DB, row!.id), 201);
  })
  .post(
    '/:id/consume',
    zValidator('json', z.object({ amount: z.number().int().min(1).optional() }), validationHook),
    async (c) => {
      const id = parsePositiveIntId(c.req.param('id'));
      if (id === null) return c.json({ error: 'invalid item id' }, 400);
      const amount = c.req.valid('json').amount ?? 1;
      const { meta } = await c.env.DB.prepare(
        `UPDATE items SET quantity = MAX(0, quantity - ?), updated_at = datetime('now') WHERE id = ?`
      )
        .bind(amount, id)
        .run();
      if (meta.changes === 0) return c.json({ error: 'not found' }, 404);
      return c.json(await getItemDetail(c.env.DB, id));
    }
  )
  .post(
    '/:id/restock',
    zValidator('json', z.object({ amount: z.number().int().min(1).optional() }), validationHook),
    async (c) => {
      const id = parsePositiveIntId(c.req.param('id'));
      if (id === null) return c.json({ error: 'invalid item id' }, 400);
      const amount = c.req.valid('json').amount ?? 1;
      const { meta } = await c.env.DB.prepare(
        `UPDATE items SET quantity = quantity + ?, updated_at = datetime('now') WHERE id = ?`
      )
        .bind(amount, id)
        .run();
      if (meta.changes === 0) return c.json({ error: 'not found' }, 404);
      return c.json(await getItemDetail(c.env.DB, id));
    }
  )
  .post(
    '/:id/mark-bought',
    zValidator(
      'json',
      z.object({
        location_id: z.number().int().positive().nullable().optional(),
        purchase_price: z.number().min(0).nullable().optional(),
        purchase_date: z.string().nullable().optional(),
        quantity: z.number().int().min(1).optional(),
      }),
      validationHook
    ),
    async (c) => {
      const id = parsePositiveIntId(c.req.param('id'));
      if (id === null) return c.json({ error: 'invalid item id' }, 400);
      const b = c.req.valid('json');
      const existing = await c.env.DB.prepare('SELECT * FROM items WHERE id = ?')
        .bind(id)
        .first<Record<string, unknown>>();
      if (!existing) return c.json({ error: 'not found' }, 404);

      const todayStr = new Date().toISOString().split('T')[0];
      const newLocationId = b.location_id !== undefined ? b.location_id : existing.location_id;
      const newPrice = b.purchase_price !== undefined ? b.purchase_price : existing.purchase_price;
      const newDate = b.purchase_date ?? existing.purchase_date ?? todayStr;
      const newQty = calcMarkBoughtQuantity(b.quantity, Number(existing.quantity));

      await c.env.DB.prepare(
        `UPDATE items SET is_wishlist = 0, location_id = ?, purchase_price = ?, purchase_date = ?, quantity = ?, updated_at = datetime('now')
         WHERE id = ?`
      )
        .bind(newLocationId, newPrice, newDate, newQty, id)
        .run();
      return c.json(await getItemDetail(c.env.DB, id));
    }
  )
  .put('/:id', zValidator('json', itemSchema.partial(), validationHook), async (c) => {
    const id = parsePositiveIntId(c.req.param('id'));
    if (id === null) return c.json({ error: 'invalid item id' }, 400);
    const b = c.req.valid('json');
    const existing = await c.env.DB.prepare('SELECT * FROM items WHERE id = ?')
      .bind(id)
      .first<Record<string, unknown>>();
    if (!existing) return c.json({ error: 'not found' }, 404);

    if (b.location_id !== undefined && b.location_id !== null) {
      const loc = await c.env.DB.prepare('SELECT id FROM locations WHERE id = ?').bind(b.location_id).first();
      if (!loc) return c.json({ error: 'location not found' }, 400);
    }

    const val = (key: keyof typeof b) => (b[key] !== undefined ? b[key] : (existing[key as string] as unknown));
    await c.env.DB.prepare(
      `UPDATE items SET name = ?, description = ?, quantity = ?, location_id = ?, serial_number = ?,
         purchase_price = ?, purchase_date = ?, purchased_from = ?, warranty_until = ?, notes = ?,
         is_archived = ?, is_consumable = ?, min_quantity = ?, is_wishlist = ?, updated_at = datetime('now')
       WHERE id = ?`
    )
      .bind(
        val('name'),
        val('description'),
        val('quantity'),
        val('location_id'),
        val('serial_number'),
        val('purchase_price'),
        val('purchase_date'),
        val('purchased_from'),
        val('warranty_until'),
        val('notes'),
        b.is_archived !== undefined ? (b.is_archived ? 1 : 0) : existing.is_archived,
        b.is_consumable !== undefined ? (b.is_consumable ? 1 : 0) : existing.is_consumable,
        val('min_quantity'),
        b.is_wishlist !== undefined ? (b.is_wishlist ? 1 : 0) : existing.is_wishlist,
        id
      )
      .run();
    if (b.label_ids !== undefined) await replaceLabels(c.env.DB, id, b.label_ids);
    return c.json(await getItemDetail(c.env.DB, id));
  })
  .delete('/:id', async (c) => {
    const id = parsePositiveIntId(c.req.param('id'));
    if (id === null) return c.json({ error: 'invalid item id' }, 400);
    const { results } = await c.env.DB.prepare('SELECT r2_key FROM photos WHERE item_id = ?')
      .bind(id)
      .all<{ r2_key: string }>();
    const { meta } = await c.env.DB.prepare('DELETE FROM items WHERE id = ?').bind(id).run();
    if (meta.changes === 0) return c.json({ error: 'not found' }, 404);
    await deleteR2Keys(
      c.env.PHOTOS,
      results.map((r) => r.r2_key)
    );
    return c.json({ ok: true });
  });
