import test from 'node:test';
import assert from 'node:assert/strict';
import { parseAdvancedSearchQuery, parseLabelIds } from '../src/search.ts';
import { calcMarkBoughtQuantity } from '../src/routes/items.ts';
import { bytesToBase64, normalizeImageContentType, parsePositiveIntId } from '../src/utils.ts';

test('parseAdvancedSearchQuery parses location, tags, and keywords accurately', () => {
  const r1 = parseAdvancedSearchQuery('drill in garage');
  assert.equal(r1.itemQuery, 'drill');
  assert.deepEqual(r1.words, ['drill']);
  assert.equal(r1.locationQuery, 'garage');
  assert.deepEqual(r1.tags, []);

  const r2 = parseAdvancedSearchQuery('in garage');
  assert.equal(r2.itemQuery, '');
  assert.deepEqual(r2.words, []);
  assert.equal(r2.locationQuery, 'garage');

  const r3 = parseAdvancedSearchQuery('#tools in garage');
  assert.equal(r3.itemQuery, '');
  assert.deepEqual(r3.words, []);
  assert.equal(r3.locationQuery, 'garage');
  assert.deepEqual(r3.tags, ['tools']);

  const r4 = parseAdvancedSearchQuery('cordless drill #tools tag:Power at workshop');
  assert.equal(r4.itemQuery, 'cordless drill');
  assert.deepEqual(r4.words, ['cordless', 'drill']);
  assert.equal(r4.locationQuery, 'workshop');
  assert.deepEqual(r4.tags, ['tools', 'power']);

  const r5 = parseAdvancedSearchQuery('C++ book in office');
  assert.equal(r5.itemQuery, 'C++ book');
  assert.deepEqual(r5.words, ['C++', 'book']);
  assert.equal(r5.locationQuery, 'office');

  const r6 = parseAdvancedSearchQuery('hammer inside shed');
  assert.equal(r6.itemQuery, 'hammer');
  assert.equal(r6.locationQuery, 'shed');
});

test('calcMarkBoughtQuantity handles out-of-stock and explicit quantities', () => {
  assert.equal(calcMarkBoughtQuantity(undefined, 0), 1);
  assert.equal(calcMarkBoughtQuantity(undefined, 5), 5);
  assert.equal(calcMarkBoughtQuantity(3, 0), 3);
  assert.equal(calcMarkBoughtQuantity(10, 5), 10);
});

test('parseLabelIds handles empty, null, and valid CSV lists safely', () => {
  assert.deepEqual(parseLabelIds(null), []);
  assert.deepEqual(parseLabelIds(undefined), []);
  assert.deepEqual(parseLabelIds(''), []);
  assert.deepEqual(parseLabelIds('1,2,3'), [1, 2, 3]);
  assert.deepEqual(parseLabelIds('42'), [42]);
  assert.deepEqual(parseLabelIds('1,abc,2'), [1, 2]);
});

test('parsePositiveIntId validates route IDs strictly', () => {
  assert.equal(parsePositiveIntId('1'), 1);
  assert.equal(parsePositiveIntId('999'), 999);
  assert.equal(parsePositiveIntId('0'), null);
  assert.equal(parsePositiveIntId('-5'), null);
  assert.equal(parsePositiveIntId('12.5'), null);
  assert.equal(parsePositiveIntId('abc'), null);
  assert.equal(parsePositiveIntId(''), null);
  assert.equal(parsePositiveIntId(undefined), null);
});

test('normalizeImageContentType accepts raster images and rejects SVG/non-images', () => {
  assert.equal(normalizeImageContentType('image/jpeg'), 'image/jpeg');
  assert.equal(normalizeImageContentType('image/jpg; charset=utf-8'), 'image/jpeg');
  assert.equal(normalizeImageContentType('IMAGE/PNG'), 'image/png');
  assert.equal(normalizeImageContentType('image/webp'), 'image/webp');
  assert.equal(normalizeImageContentType('image/svg+xml'), null);
  assert.equal(normalizeImageContentType('text/html'), null);
  assert.equal(normalizeImageContentType(undefined), null);
});

test('bytesToBase64 encodes binary data accurately across chunk boundaries', () => {
  const bytes = new Uint8Array([72, 101, 108, 108, 111]); // "Hello"
  assert.equal(bytesToBase64(bytes), 'SGVsbG8=');

  // Larger than 32KB chunk size
  const large = new Uint8Array(40_000);
  large.fill(65); // 'A'
  const b64 = bytesToBase64(large);
  assert.equal(atob(b64).length, 40_000);
});
