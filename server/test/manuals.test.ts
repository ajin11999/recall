import test from 'node:test';
import assert from 'node:assert/strict';
import {
  beautifyRawTextLocally,
  detectAiCapabilities,
  parseAiManualResponse,
  processManualWithAi,
} from '../src/ai.ts';
import type { Bindings } from '../src/types.ts';

function fakeBindings(overrides: Partial<Bindings> = {}): Bindings {
  return {
    DB: {} as D1Database,
    PHOTOS: {} as R2Bucket,
    SESSION_SECRET: 'test-secret',
    PASSWORD_HASH: 'pbkdf2:1:aa:bb',
    ...overrides,
  };
}

test('detectAiCapabilities respects provider priority: gemini > openai > cloudflare > none', () => {
  assert.deepEqual(detectAiCapabilities(fakeBindings()), {
    available: false,
    provider: 'none',
    vision: false,
    model: null,
  });

  const cf = detectAiCapabilities(fakeBindings({ AI: {} as Ai }));
  assert.equal(cf.available, true);
  assert.equal(cf.provider, 'cloudflare');
  assert.equal(cf.vision, true);

  const openai = detectAiCapabilities(fakeBindings({ AI: {} as Ai, AI_API_KEY: 'sk-test' }));
  assert.equal(openai.provider, 'openai');
  assert.equal(openai.model, 'gpt-4o-mini');

  const gemini = detectAiCapabilities(
    fakeBindings({ AI: {} as Ai, AI_API_KEY: 'sk-test', GEMINI_API_KEY: 'gem-key' })
  );
  assert.equal(gemini.provider, 'gemini');
  assert.equal(gemini.model, 'gemini-2.5-flash');
});

test('beautifyRawTextLocally structures OCR text into headings, callouts, steps, and spec tables', () => {
  const raw = `
SAFETY INSTRUCTIONS
WARNING: Do not immerse the base unit in water.
• Always unplug before cleaning
• Keep away from children

HOW TO USE
1. Fill the water reservoir to MAX.
2. Press the Power button to start opera-
tion.

SPECIFICATIONS
Power: 1200W
Voltage: 220V 50Hz
Weight: 1.4 kg
`;

  const md = beautifyRawTextLocally(raw, { title: 'Electric Kettle' });
  assert.match(md, /^# Electric Kettle/m);
  assert.match(md, /## Safety Instructions/);
  assert.match(md, /> \*\*WARNING:\*\* Do not immerse the base unit in water\./);
  assert.match(md, /- Always unplug before cleaning/);
  assert.match(md, /1\. Fill the water reservoir to MAX\./);
  assert.match(md, /2\. Press the Power button to start operation\./);
  assert.match(md, /\| Specification \| Value \|/);
  assert.match(md, /\| \*\*Power\*\* \| 1200W \|/);
  assert.match(md, /\| \*\*Voltage\*\* \| 220V 50Hz \|/);
});

test('parseAiManualResponse extracts metadata block and strips outer markdown fences', () => {
  const sample = `\`\`\`markdown
<!--META
title: Panasonic Rice Cooker Guide
brand: Panasonic
model: SR-CEZ18
summary: Quick start, cooking modes, and cleaning guide.
source_language: ja
-->

# Panasonic Rice Cooker

## Quick Start
1. Rinse rice thoroughly.
\`\`\``;

  const parsed = parseAiManualResponse(sample);
  assert.equal(parsed.suggestedTitle, 'Panasonic Rice Cooker Guide');
  assert.equal(parsed.suggestedBrand, 'Panasonic');
  assert.equal(parsed.suggestedModelNumber, 'SR-CEZ18');
  assert.equal(parsed.suggestedSummary, 'Quick start, cooking modes, and cleaning guide.');
  assert.equal(parsed.detectedLanguage, 'ja');
  assert.equal(parsed.markdown.startsWith('# Panasonic Rice Cooker'), true);
});

test('processManualWithAi falls back to local beautifier when no AI provider is configured', async () => {
  const res = await processManualWithAi(fakeBindings(), {
    mode: 'beautify_text',
    targetLanguage: 'original',
    titleHint: 'Mini Fan',
    rawText: 'OPERATION\n1. Press button once for low speed.\nCAUTION: Keep fingers clear.',
  });

  assert.equal(res.provider, 'local');
  assert.match(res.markdown, /# Mini Fan/);
  assert.match(res.markdown, /## Operation/);
  assert.match(res.markdown, /> \*\*CAUTION:\*\* Keep fingers clear\./);
});

test('processManualWithAi invokes Cloudflare Workers AI when bound', async () => {
  let calledModel = '';
  const mockAi = {
    run: async (model: string) => {
      calledModel = model;
      return {
        response: `<!--META
title: Coffee Grinder
brand: Timemore
model: C3
summary: Dial settings and burrs cleaning guide.
source_language: en
-->
# Coffee Grinder
## Grind Settings
- Espresso: 7-8 clicks`,
      };
    },
  } as unknown as Ai;

  const res = await processManualWithAi(fakeBindings({ AI: mockAi }), {
    mode: 'vision',
    targetLanguage: 'id',
    images: [{ bytes: new Uint8Array([1, 2, 3]).buffer, contentType: 'image/jpeg' }],
  });

  assert.equal(calledModel, '@cf/meta/llama-4-scout-17b-16e-instruct');
  assert.equal(res.provider, 'cloudflare');
  assert.equal(res.suggestedBrand, 'Timemore');
  assert.equal(res.suggestedModelNumber, 'C3');
  assert.match(res.markdown, /# Coffee Grinder/);
});
