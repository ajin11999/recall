import type { Context } from 'hono';
import type { ZodError } from 'zod';

const ALLOWED_IMAGE_TYPES = new Set([
  'image/jpeg',
  'image/jpg',
  'image/png',
  'image/webp',
  'image/gif',
  'image/heic',
  'image/heif',
  'image/avif',
]);

/** Strictly parses a positive integer route ID (e.g. "42" -> 42, "abc" -> null, "0" -> null). */
export function parsePositiveIntId(raw: string | undefined): number | null {
  if (!raw || !/^\d+$/.test(raw)) return null;
  const n = Number(raw);
  if (!Number.isSafeInteger(n) || n <= 0) return null;
  return n;
}

/** Validates and normalizes an uploaded image MIME type (rejects SVG and non-images). */
export function normalizeImageContentType(raw: string | undefined): string | null {
  if (!raw) return null;
  const mime = raw.split(';')[0].trim().toLowerCase();
  if (!ALLOWED_IMAGE_TYPES.has(mime)) return null;
  return mime === 'image/jpg' ? 'image/jpeg' : mime;
}

/** Formats Zod validation errors cleanly into `{ error: "..." }` so clients can display them directly. */
export function validationHook(
  result: { success: true; data: unknown } | { success: false; error: ZodError },
  c: Context
) {
  if (!result.success) {
    const issues = result.error.issues
      .slice(0, 3)
      .map((i) => (i.path.length ? `${i.path.join('.')}: ${i.message}` : i.message))
      .join('; ');
    return c.json({ error: issues || 'invalid request payload' }, 400);
  }
}

/** Encodes binary bytes to base64 safely in chunks (avoids call-stack overflow on large images). */
export function bytesToBase64(data: ArrayBuffer | Uint8Array): string {
  const bytes = data instanceof Uint8Array ? data : new Uint8Array(data);
  const chunkSize = 0x8000;
  const parts: string[] = [];
  for (let i = 0; i < bytes.length; i += chunkSize) {
    const slice = bytes.subarray(i, Math.min(i + chunkSize, bytes.length));
    let bin = '';
    for (let j = 0; j < slice.length; j++) {
      bin += String.fromCharCode(slice[j]);
    }
    parts.push(bin);
  }
  return btoa(parts.join(''));
}

/** Safely deletes R2 keys in chunks to stay well below R2 batch limits. */
export async function deleteR2Keys(bucket: R2Bucket, keys: string[]): Promise<void> {
  if (keys.length === 0) return;
  const chunkSize = 500;
  for (let i = 0; i < keys.length; i += chunkSize) {
    await bucket.delete(keys.slice(i, i + chunkSize));
  }
}
