export interface ParsedSearchQuery {
  itemQuery: string;
  words: string[];
  locationQuery: string | null;
  tags: string[];
}

/**
 * Parses natural-language "True Recall" search queries such as:
 * - "drill in garage"
 * - "in garage"
 * - "#tools in garage"
 * - "cordless drill #tools at workshop"
 * - "hammer inside shed"
 * - "C++ book in office"
 */
export function parseAdvancedSearchQuery(q: string): ParsedSearchQuery {
  let decodedQ = q.trim();
  const tags: string[] = [];

  // Extract #tag or tag:name tokens
  const tagRegex = /(?:#|tag:)([a-zA-Z0-9_-]+)/g;
  let match: RegExpExecArray | null;
  while ((match = tagRegex.exec(decodedQ)) !== null) {
    const tag = match[1].toLowerCase();
    if (!tags.includes(tag)) tags.push(tag);
  }
  decodedQ = decodedQ.replace(tagRegex, '').replace(/\s+/g, ' ').trim();

  // Extract trailing location clause (e.g. "drill in garage", "in garage", "hammer inside shed")
  let itemQuery = decodedQ;
  let locationQuery: string | null = null;
  const locRegex = /^(?:(.*?)\s+)?(?:in|at|inside)\s+(.+)$/i;
  const locMatch = decodedQ.match(locRegex);

  if (locMatch) {
    itemQuery = (locMatch[1] ?? '').trim();
    locationQuery = locMatch[2].trim();
  }

  const words = itemQuery ? itemQuery.split(/\s+/).filter(Boolean) : [];
  return { itemQuery, words, locationQuery, tags };
}

export function parseLabelIds(raw: unknown): number[] {
  if (typeof raw !== 'string' || raw.length === 0) return [];
  return raw
    .split(',')
    .filter(Boolean)
    .map(Number)
    .filter((n) => Number.isFinite(n));
}
