import { Hono } from 'hono';
import { z } from 'zod';
import { zValidator } from '@hono/zod-validator';
import type { App, Bindings } from '../types';
import { processManualWithAi, type ManualImageInput } from '../ai';
import { deleteR2Keys, normalizeImageContentType, parsePositiveIntId, validationHook } from '../utils';

const MAX_PAGE_BYTES = 10 * 1024 * 1024; // 10 MB per scanned page
const MAX_AI_PAGES_PER_CALL = 6; // Keep payload/timeout comfortable for Workers

const manualSchema = z.object({
  item_id: z.number().int().positive().nullable().optional(),
  title: z.string().trim().min(1),
  brand: z.string().trim().nullable().optional(),
  model_number: z.string().trim().nullable().optional(),
  summary: z.string().trim().nullable().optional(),
  language: z.string().trim().min(2).max(16).optional(),
  source_language: z.string().trim().max(16).nullable().optional(),
  markdown_content: z.string().optional(),
  raw_ocr_text: z.string().nullable().optional(),
});

const processSchema = z.object({
  mode: z.enum(['vision', 'beautify_text', 'translate']),
  target_language: z.string().trim().min(2).max(32).default('original'),
  page_ids: z.array(z.number().int().positive()).max(MAX_AI_PAGES_PER_CALL).optional(),
  raw_text: z.string().nullable().optional(),
  append: z.boolean().optional(),
  apply_metadata: z.boolean().optional(),
});

async function getManualDetail(db: Bindings['DB'], id: number) {
  const [manualRes, pagesRes] = await db.batch([
    db
      .prepare(
        `SELECT m.*,
                i.name AS item_name,
                (SELECT p.id FROM photos p WHERE p.item_id = i.id ORDER BY p.sort_order ASC, p.id ASC LIMIT 1) AS item_cover_photo_id
         FROM manuals m
         LEFT JOIN items i ON i.id = m.item_id
         WHERE m.id = ?`
      )
      .bind(id),
    db
      .prepare(
        `SELECT id, manual_id, content_type, size, sort_order, ocr_text, created_at
         FROM manual_pages
         WHERE manual_id = ?
         ORDER BY sort_order ASC, id ASC`
      )
      .bind(id),
  ]);

  const row = manualRes.results[0];
  if (!row) return null;
  const pages = pagesRes.results as { id: number }[];
  return {
    ...row,
    cover_page_id: pages[0]?.id ?? null,
    page_count: pages.length,
    pages,
  };
}

/** Mounted at /api — handles /manuals/* and /manual-pages/*. */
export const manuals = new Hono<App>()
  .get('/manuals', async (c) => {
    const q = c.req.query('q')?.trim() ?? '';
    const itemId = parsePositiveIntId(c.req.query('item_id'));
    const language = c.req.query('language')?.trim() ?? '';
    const page = Math.max(1, Number(c.req.query('page') ?? 1) || 1);
    const perPage = Math.min(100, Math.max(1, Number(c.req.query('per_page') ?? 50) || 50));

    const where: string[] = [];
    const params: unknown[] = [];

    if (itemId !== null) {
      where.push('m.item_id = ?');
      params.push(itemId);
    }
    if (language) {
      where.push('LOWER(m.language) = ?');
      params.push(language.toLowerCase());
    }
    if (q) {
      const words = q.split(/\s+/).filter(Boolean);
      for (const word of words) {
        const like = `%${word.toLowerCase()}%`;
        where.push(
          `(LOWER(m.title) LIKE ? OR LOWER(COALESCE(m.brand, '')) LIKE ? OR LOWER(COALESCE(m.model_number, '')) LIKE ? OR LOWER(COALESCE(m.summary, '')) LIKE ? OR LOWER(m.markdown_content) LIKE ? OR LOWER(COALESCE(i.name, '')) LIKE ?)`
        );
        params.push(like, like, like, like, like, like);
      }
    }

    const whereSql = where.length ? `WHERE ${where.join(' AND ')}` : '';

    const [list, count] = await c.env.DB.batch([
      c.env.DB.prepare(
        `SELECT m.id, m.item_id, m.title, m.brand, m.model_number, m.summary, m.language, m.source_language,
                m.created_at, m.updated_at,
                SUBSTR(m.markdown_content, 1, 240) AS preview_excerpt,
                LENGTH(m.markdown_content) AS content_length,
                i.name AS item_name,
                (SELECT mp.id FROM manual_pages mp WHERE mp.manual_id = m.id ORDER BY mp.sort_order ASC, mp.id ASC LIMIT 1) AS cover_page_id,
                (SELECT COUNT(*) FROM manual_pages mp WHERE mp.manual_id = m.id) AS page_count
         FROM manuals m
         LEFT JOIN items i ON i.id = m.item_id
         ${whereSql}
         ORDER BY m.updated_at DESC, m.id DESC
         LIMIT ? OFFSET ?`
      ).bind(...params, perPage, (page - 1) * perPage),
      c.env.DB.prepare(
        `SELECT COUNT(*) AS n
         FROM manuals m
         LEFT JOIN items i ON i.id = m.item_id
         ${whereSql}`
      ).bind(...params),
    ]);

    return c.json({
      manuals: list.results,
      page,
      per_page: perPage,
      total: (count.results[0] as { n: number }).n,
    });
  })
  .get('/manuals/:id', async (c) => {
    const id = parsePositiveIntId(c.req.param('id'));
    if (id === null) return c.json({ error: 'invalid manual id' }, 400);
    const detail = await getManualDetail(c.env.DB, id);
    if (!detail) return c.json({ error: 'not found' }, 404);
    return c.json(detail);
  })
  .post('/manuals', zValidator('json', manualSchema, validationHook), async (c) => {
    const b = c.req.valid('json');
    if (b.item_id != null) {
      const item = await c.env.DB.prepare('SELECT id FROM items WHERE id = ?').bind(b.item_id).first();
      if (!item) return c.json({ error: 'linked item not found' }, 400);
    }
    const row = await c.env.DB.prepare(
      `INSERT INTO manuals (item_id, title, brand, model_number, summary, language, source_language, markdown_content, raw_ocr_text)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?) RETURNING id`
    )
      .bind(
        b.item_id ?? null,
        b.title,
        b.brand || null,
        b.model_number || null,
        b.summary || null,
        b.language ?? 'en',
        b.source_language || null,
        b.markdown_content ?? '',
        b.raw_ocr_text ?? null
      )
      .first<{ id: number }>();

    return c.json(await getManualDetail(c.env.DB, row!.id), 201);
  })
  .put('/manuals/:id', zValidator('json', manualSchema.partial(), validationHook), async (c) => {
    const id = parsePositiveIntId(c.req.param('id'));
    if (id === null) return c.json({ error: 'invalid manual id' }, 400);
    const existing = await c.env.DB.prepare('SELECT * FROM manuals WHERE id = ?')
      .bind(id)
      .first<Record<string, unknown>>();
    if (!existing) return c.json({ error: 'not found' }, 404);

    const b = c.req.valid('json');
    if (b.item_id !== undefined && b.item_id !== null) {
      const item = await c.env.DB.prepare('SELECT id FROM items WHERE id = ?').bind(b.item_id).first();
      if (!item) return c.json({ error: 'linked item not found' }, 400);
    }

    const val = (key: keyof typeof b) => (b[key] !== undefined ? b[key] : (existing[key as string] as unknown));
    await c.env.DB.prepare(
      `UPDATE manuals
       SET item_id = ?, title = ?, brand = ?, model_number = ?, summary = ?,
           language = ?, source_language = ?, markdown_content = ?, raw_ocr_text = ?,
           updated_at = datetime('now')
       WHERE id = ?`
    )
      .bind(
        val('item_id'),
        val('title'),
        val('brand'),
        val('model_number'),
        val('summary'),
        val('language'),
        val('source_language'),
        val('markdown_content'),
        val('raw_ocr_text'),
        id
      )
      .run();

    return c.json(await getManualDetail(c.env.DB, id));
  })
  .delete('/manuals/:id', async (c) => {
    const id = parsePositiveIntId(c.req.param('id'));
    if (id === null) return c.json({ error: 'invalid manual id' }, 400);
    const { results } = await c.env.DB.prepare('SELECT r2_key FROM manual_pages WHERE manual_id = ?')
      .bind(id)
      .all<{ r2_key: string }>();
    const { meta } = await c.env.DB.prepare('DELETE FROM manuals WHERE id = ?').bind(id).run();
    if (meta.changes === 0) return c.json({ error: 'not found' }, 404);
    await deleteR2Keys(
      c.env.PHOTOS,
      results.map((r) => r.r2_key)
    );
    return c.json({ ok: true });
  })
  // ---- Manual pages (scanned photos stored in R2) ----
  .post('/manuals/:id/pages', async (c) => {
    const manualId = parsePositiveIntId(c.req.param('id'));
    if (manualId === null) return c.json({ error: 'invalid manual id' }, 400);
    const manual = await c.env.DB.prepare('SELECT id FROM manuals WHERE id = ?').bind(manualId).first();
    if (!manual) return c.json({ error: 'manual not found' }, 404);

    const contentType = normalizeImageContentType(c.req.header('Content-Type'));
    if (!contentType) {
      return c.json({ error: 'body must be a valid raster image (JPEG, PNG, WebP, GIF, HEIC, AVIF)' }, 415);
    }

    const data = await c.req.arrayBuffer();
    if (data.byteLength === 0) return c.json({ error: 'empty body' }, 400);
    if (data.byteLength > MAX_PAGE_BYTES) return c.json({ error: 'page image exceeds 10 MB limit' }, 413);

    const key = `manuals/${manualId}/${crypto.randomUUID()}`;
    await c.env.PHOTOS.put(key, data, { httpMetadata: { contentType } });
    try {
      const row = await c.env.DB.prepare(
        `INSERT INTO manual_pages (manual_id, r2_key, content_type, size, sort_order)
         VALUES (?, ?, ?, ?, (SELECT COALESCE(MAX(sort_order), -1) + 1 FROM manual_pages WHERE manual_id = ?))
         RETURNING id, manual_id, content_type, size, sort_order, ocr_text, created_at`
      )
        .bind(manualId, key, contentType, data.byteLength, manualId)
        .first();
      await c.env.DB.prepare("UPDATE manuals SET updated_at = datetime('now') WHERE id = ?").bind(manualId).run();
      return c.json(row, 201);
    } catch (err) {
      await c.env.PHOTOS.delete(key);
      throw err;
    }
  })
  .put(
    '/manuals/:id/pages/reorder',
    zValidator('json', z.object({ page_ids: z.array(z.number().int().positive()) }), validationHook),
    async (c) => {
      const manualId = parsePositiveIntId(c.req.param('id'));
      if (manualId === null) return c.json({ error: 'invalid manual id' }, 400);
      const manual = await c.env.DB.prepare('SELECT id FROM manuals WHERE id = ?').bind(manualId).first();
      if (!manual) return c.json({ error: 'manual not found' }, 404);

      const { page_ids } = c.req.valid('json');
      if (page_ids.length === 0) return c.json({ ok: true });

      const stmts = page_ids.map((pageId, index) =>
        c.env.DB.prepare('UPDATE manual_pages SET sort_order = ? WHERE id = ? AND manual_id = ?').bind(
          index,
          pageId,
          manualId
        )
      );
      await c.env.DB.batch(stmts);
      return c.json({ ok: true });
    }
  )
  .put(
    '/manual-pages/:id',
    zValidator('json', z.object({ ocr_text: z.string().nullable() }), validationHook),
    async (c) => {
      const id = parsePositiveIntId(c.req.param('id'));
      if (id === null) return c.json({ error: 'invalid page id' }, 400);
      const { ocr_text } = c.req.valid('json');
      const row = await c.env.DB.prepare(
        'UPDATE manual_pages SET ocr_text = ? WHERE id = ? RETURNING id, manual_id, content_type, size, sort_order, ocr_text, created_at'
      )
        .bind(ocr_text, id)
        .first();
      if (!row) return c.json({ error: 'not found' }, 404);
      return c.json(row);
    }
  )
  .get('/manual-pages/:id', async (c) => {
    const id = parsePositiveIntId(c.req.param('id'));
    if (id === null) return c.json({ error: 'invalid page id' }, 400);
    const row = await c.env.DB.prepare('SELECT r2_key, content_type FROM manual_pages WHERE id = ?')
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
  .delete('/manual-pages/:id', async (c) => {
    const id = parsePositiveIntId(c.req.param('id'));
    if (id === null) return c.json({ error: 'invalid page id' }, 400);
    const row = await c.env.DB.prepare('SELECT r2_key, manual_id FROM manual_pages WHERE id = ?')
      .bind(id)
      .first<{ r2_key: string; manual_id: number }>();
    if (!row) return c.json({ error: 'not found' }, 404);
    await c.env.DB.prepare('DELETE FROM manual_pages WHERE id = ?').bind(id).run();
    await c.env.PHOTOS.delete(row.r2_key);
    await c.env.DB.prepare("UPDATE manuals SET updated_at = datetime('now') WHERE id = ?").bind(row.manual_id).run();
    return c.json({ ok: true });
  })
  // ---- AI Vision OCR / Translate / Beautify to Markdown ----
  .post('/manuals/:id/process', zValidator('json', processSchema, validationHook), async (c) => {
    const id = parsePositiveIntId(c.req.param('id'));
    if (id === null) return c.json({ error: 'invalid manual id' }, 400);

    const existing = await c.env.DB.prepare('SELECT * FROM manuals WHERE id = ?')
      .bind(id)
      .first<{
        id: number;
        title: string;
        brand: string | null;
        model_number: string | null;
        summary: string | null;
        language: string;
        source_language: string | null;
        markdown_content: string;
        raw_ocr_text: string | null;
      }>();
    if (!existing) return c.json({ error: 'not found' }, 404);

    const b = c.req.valid('json');
    const images: ManualImageInput[] = [];

    if (b.mode === 'vision') {
      const pageRows = b.page_ids?.length
        ? (
            await c.env.DB.prepare(
              `SELECT id, r2_key, content_type FROM manual_pages
               WHERE manual_id = ? AND id IN (${b.page_ids.map(() => '?').join(',')})
               ORDER BY sort_order ASC, id ASC`
            )
              .bind(id, ...b.page_ids)
              .all<{ id: number; r2_key: string; content_type: string }>()
          ).results
        : (
            await c.env.DB.prepare(
              `SELECT id, r2_key, content_type FROM manual_pages
               WHERE manual_id = ?
               ORDER BY sort_order ASC, id ASC
               LIMIT ?`
            )
              .bind(id, MAX_AI_PAGES_PER_CALL)
              .all<{ id: number; r2_key: string; content_type: string }>()
          ).results;

      if (pageRows.length === 0) {
        return c.json({ error: 'no manual pages found to scan — upload at least one page photo first' }, 400);
      }

      for (const page of pageRows) {
        const obj = await c.env.PHOTOS.get(page.r2_key);
        if (!obj) continue;
        images.push({
          bytes: await obj.arrayBuffer(),
          contentType: page.content_type,
        });
      }
      if (images.length === 0) {
        return c.json({ error: 'page images missing from storage' }, 404);
      }
    }

    const rawText = b.raw_text?.trim() || existing.raw_ocr_text || null;
    if (b.mode === 'beautify_text' && !rawText && !existing.markdown_content.trim()) {
      return c.json({ error: 'no OCR text or markdown content available to beautify' }, 400);
    }
    if (b.mode === 'translate' && !existing.markdown_content.trim()) {
      return c.json({ error: 'manual has no markdown content to translate yet' }, 400);
    }

    try {
      const result = await processManualWithAi(c.env, {
        mode: b.mode,
        targetLanguage: b.target_language,
        titleHint: existing.title,
        images,
        rawText,
        existingMarkdown: existing.markdown_content,
      });

      const mergedMarkdown =
        b.append && existing.markdown_content.trim().length > 0
          ? `${existing.markdown_content.trim()}\n\n---\n\n${result.markdown}`
          : result.markdown;

      const applyMeta = b.apply_metadata !== false;
      const isGenericTitle =
        !existing.title ||
        /^untitled/i.test(existing.title) ||
        /^scanned manual/i.test(existing.title) ||
        /^new manual/i.test(existing.title);

      const nextTitle =
        applyMeta && isGenericTitle && result.suggestedTitle ? result.suggestedTitle : existing.title;
      const nextBrand = applyMeta && !existing.brand && result.suggestedBrand ? result.suggestedBrand : existing.brand;
      const nextModel =
        applyMeta && !existing.model_number && result.suggestedModelNumber
          ? result.suggestedModelNumber
          : existing.model_number;
      const nextSummary =
        applyMeta && !existing.summary && result.suggestedSummary ? result.suggestedSummary : existing.summary;
      const nextLang =
        b.target_language !== 'original' ? b.target_language : result.detectedLanguage || existing.language;
      const nextSourceLang = result.detectedLanguage || existing.source_language;

      await c.env.DB.prepare(
        `UPDATE manuals
         SET title = ?, brand = ?, model_number = ?, summary = ?,
             language = ?, source_language = ?, markdown_content = ?,
             raw_ocr_text = COALESCE(?, raw_ocr_text),
             updated_at = datetime('now')
         WHERE id = ?`
      )
        .bind(
          nextTitle,
          nextBrand,
          nextModel,
          nextSummary,
          nextLang,
          nextSourceLang,
          mergedMarkdown,
          b.raw_text?.trim() || null,
          id
        )
        .run();

      const detail = await getManualDetail(c.env.DB, id);
      return c.json({
        manual: detail,
        ai_provider: result.provider,
      });
    } catch (err) {
      const msg = err instanceof Error ? err.message : 'failed to process manual';
      return c.json({ error: msg }, 422);
    }
  });
