import { Hono } from 'hono';
import type { App } from '../types';
import { detectAiCapabilities } from '../ai';

/** Mounted at /api — exposes server capabilities and inventory dashboard stats. */
export const stats = new Hono<App>()
  .get('/capabilities', (c) => {
    const ai = detectAiCapabilities(c.env);
    return c.json({
      version: '2.0.0',
      ai_available: ai.available,
      ai_provider: ai.provider,
      ai_vision: ai.vision,
      ai_model: ai.model,
    });
  })
  .get('/stats', async (c) => {
    const [itemStats, maintStats, manualCount, locationCount, labelCount] = await c.env.DB.batch([
      c.env.DB.prepare(`
        SELECT
          SUM(CASE WHEN is_archived = 0 AND is_wishlist = 0 THEN 1 ELSE 0 END) AS total_items,
          SUM(CASE WHEN is_archived = 0 AND is_wishlist = 0 AND is_consumable = 1 THEN 1 ELSE 0 END) AS total_consumables,
          SUM(CASE WHEN is_archived = 0 AND is_wishlist = 0 AND is_consumable = 1 AND quantity <= min_quantity THEN 1 ELSE 0 END) AS low_stock_count,
          SUM(CASE WHEN is_archived = 0 AND is_wishlist = 0 AND is_consumable = 1 AND quantity = 0 THEN 1 ELSE 0 END) AS out_of_stock_count,
          SUM(CASE WHEN is_archived = 0 AND is_wishlist = 1 THEN 1 ELSE 0 END) AS wishlist_count,
          SUM(CASE WHEN is_archived = 1 THEN 1 ELSE 0 END) AS archived_count,
          COALESCE(SUM(CASE WHEN is_archived = 0 AND is_wishlist = 0 THEN COALESCE(purchase_price, 0) * CASE WHEN quantity > 0 THEN quantity ELSE 1 END ELSE 0 END), 0) AS total_value
        FROM items
      `),
      c.env.DB.prepare(`
        SELECT
          SUM(CASE WHEN ms.next_due_date < date('now') THEN 1 ELSE 0 END) AS overdue_count,
          SUM(CASE WHEN ms.next_due_date >= date('now') AND ms.next_due_date <= date('now', '+30 days') THEN 1 ELSE 0 END) AS upcoming_30d_count
        FROM maintenance_schedules ms
        JOIN items i ON i.id = ms.item_id
        WHERE i.is_archived = 0 AND i.is_wishlist = 0
      `),
      c.env.DB.prepare('SELECT COUNT(*) AS n FROM manuals'),
      c.env.DB.prepare('SELECT COUNT(*) AS n FROM locations'),
      c.env.DB.prepare('SELECT COUNT(*) AS n FROM labels'),
    ]);

    const iRow = (itemStats.results[0] ?? {}) as Record<string, number | null>;
    const mRow = (maintStats.results[0] ?? {}) as Record<string, number | null>;

    return c.json({
      total_items: iRow.total_items ?? 0,
      total_consumables: iRow.total_consumables ?? 0,
      low_stock_count: iRow.low_stock_count ?? 0,
      out_of_stock_count: iRow.out_of_stock_count ?? 0,
      wishlist_count: iRow.wishlist_count ?? 0,
      archived_count: iRow.archived_count ?? 0,
      total_value: iRow.total_value ?? 0,
      overdue_maintenance_count: mRow.overdue_count ?? 0,
      upcoming_maintenance_count: mRow.upcoming_30d_count ?? 0,
      total_manuals: (manualCount.results[0] as { n: number } | undefined)?.n ?? 0,
      total_locations: (locationCount.results[0] as { n: number } | undefined)?.n ?? 0,
      total_labels: (labelCount.results[0] as { n: number } | undefined)?.n ?? 0,
    });
  });
