import type { Bindings } from './types';
import { bytesToBase64 } from './utils';

export type AiProvider = 'gemini' | 'openai' | 'cloudflare' | 'none';

export interface AiCapabilities {
  available: boolean;
  provider: AiProvider;
  vision: boolean;
  model: string | null;
}

export interface ManualImageInput {
  bytes: ArrayBuffer;
  contentType: string;
}

export interface ManualProcessInput {
  mode: 'vision' | 'beautify_text' | 'translate';
  targetLanguage: string; // e.g., 'original', 'en', 'id', 'ja', etc.
  titleHint?: string | null;
  images?: ManualImageInput[];
  rawText?: string | null;
  existingMarkdown?: string | null;
}

export interface ManualProcessResult {
  markdown: string;
  provider: AiProvider | 'local';
  suggestedTitle?: string | null;
  suggestedBrand?: string | null;
  suggestedModelNumber?: string | null;
  suggestedSummary?: string | null;
  detectedLanguage?: string | null;
}

const LANGUAGE_NAMES: Record<string, string> = {
  original: 'the original language of the manual',
  en: 'English',
  id: 'Indonesian (Bahasa Indonesia)',
  ja: 'Japanese',
  zh: 'Chinese (Simplified)',
  ko: 'Korean',
  es: 'Spanish',
  fr: 'French',
  de: 'German',
  pt: 'Portuguese',
  it: 'Italian',
  nl: 'Dutch',
  vi: 'Vietnamese',
  th: 'Thai',
  ms: 'Malay',
};

export function languageDisplayName(code: string): string {
  const normalized = code.trim().toLowerCase();
  return LANGUAGE_NAMES[normalized] ?? code;
}

export function detectAiCapabilities(env: Bindings): AiCapabilities {
  if (env.GEMINI_API_KEY && env.GEMINI_API_KEY.trim().length > 0) {
    return {
      available: true,
      provider: 'gemini',
      vision: true,
      model: env.GEMINI_MODEL?.trim() || 'gemini-2.5-flash',
    };
  }
  if (env.AI_API_KEY && env.AI_API_KEY.trim().length > 0) {
    return {
      available: true,
      provider: 'openai',
      vision: true,
      model: env.AI_MODEL?.trim() || 'gpt-4o-mini',
    };
  }
  if (env.AI) {
    return {
      available: true,
      provider: 'cloudflare',
      vision: true,
      model: env.CLOUDFLARE_AI_MODEL?.trim() || '@cf/meta/llama-4-scout-17b-16e-instruct',
    };
  }
  return {
    available: false,
    provider: 'none',
    vision: false,
    model: null,
  };
}

/**
 * Deterministic offline Markdown beautifier for raw OCR text.
 * Cleans hyphenation/noise, structures headings, numbered steps, bullets,
 * safety callout blockquotes, and key-value specification tables.
 */
export function beautifyRawTextLocally(rawText: string, options?: { title?: string | null }): string {
  const normalized = rawText
    .replace(/\r\n/g, '\n')
    .replace(/\r/g, '\n')
    // Re-join words broken across line endings with a hyphen (e.g. "opera-\ntion" -> "operation")
    .replace(/([a-zA-Z])-\n([a-z])/g, '$1$2')
    .trim();

  if (!normalized) return '';

  const rawLines = normalized.split('\n');
  const out: string[] = [];
  let inSpecTable = false;
  let pendingSpecs: [string, string][] = [];

  const flushSpecs = () => {
    if (pendingSpecs.length === 0) return;
    if (pendingSpecs.length >= 2) {
      out.push('');
      out.push('| Specification | Value |');
      out.push('| --- | --- |');
      for (const [k, v] of pendingSpecs) {
        out.push(`| **${k}** | ${v} |`);
      }
      out.push('');
    } else {
      const [k, v] = pendingSpecs[0];
      out.push(`- **${k}:** ${v}`);
    }
    pendingSpecs = [];
    inSpecTable = false;
  };

  if (options?.title && options.title.trim()) {
    out.push(`# ${options.title.trim()}`);
    out.push('');
  }

  for (let i = 0; i < rawLines.length; i++) {
    const line = rawLines[i].trim().replace(/\s{2,}/g, ' ');
    if (!line) {
      flushSpecs();
      if (out.length > 0 && out[out.length - 1] !== '') out.push('');
      continue;
    }

    // Safety / callout prefixes
    const calloutMatch = line.match(/^(WARNING|CAUTION|DANGER|IMPORTANT|NOTE|TIP|PERHATIAN|PERINGATAN)\s*[:!\-–]?\s*(.*)$/i);
    if (calloutMatch) {
      flushSpecs();
      const tag = calloutMatch[1].toUpperCase();
      const rest = calloutMatch[2].trim();
      out.push('');
      out.push(rest ? `> **${tag}:** ${rest}` : `> **${tag}**`);
      out.push('');
      continue;
    }

    // Bullet points (•, ●, ▪, *, -)
    const bulletMatch = line.match(/^[•●▪▫◦‣∙*\-–—]\s+(.+)$/);
    if (bulletMatch) {
      flushSpecs();
      out.push(`- ${bulletMatch[1].trim()}`);
      continue;
    }

    // Numbered steps (1., 1), Step 1:)
    const stepMatch = line.match(/^(?:step\s+)?(\d{1,2})[.)\-:]\s+(.+)$/i);
    if (stepMatch) {
      flushSpecs();
      out.push(`${stepMatch[1]}. ${stepMatch[2].trim()}`);
      continue;
    }

    // Key: Value specs (short key, clear separator)
    const kvMatch = line.match(/^([A-Za-z0-9 /()_-]{2,32})\s*[:：]\s+(.{1,80})$/);
    if (kvMatch && !kvMatch[1].toLowerCase().startsWith('http')) {
      inSpecTable = true;
      pendingSpecs.push([kvMatch[1].trim(), kvMatch[2].trim()]);
      continue;
    }

    if (inSpecTable) {
      flushSpecs();
    }

    // Heading heuristic: short ALL-CAPS line or numbered section heading without ending punctuation
    const letters = line.replace(/[^a-zA-Z]/g, '');
    const isAllCapsHeading =
      letters.length >= 3 &&
      letters === letters.toUpperCase() &&
      line.length <= 64 &&
      !/[.?!]$/.test(line);

    const isSectionKeyword =
      /^(overview|introduction|getting started|quick start|safety|specifications?|operation|how to use|controls?|buttons?|troubleshooting|maintenance|cleaning|warranty|package contents?|parts?|cara penggunaan|spesifikasi|perawatan|keamanan)\b/i.test(
        line
      ) && line.length <= 56;

    if (isAllCapsHeading || isSectionKeyword) {
      const formatted = isAllCapsHeading
        ? line
            .toLowerCase()
            .replace(/\b\w/g, (ch) => ch.toUpperCase())
        : line;
      out.push('');
      out.push(`## ${formatted}`);
      out.push('');
      continue;
    }

    // Regular paragraph line — merge with previous plain paragraph line if appropriate
    const prev = out[out.length - 1];
    if (
      prev &&
      prev !== '' &&
      !prev.startsWith('#') &&
      !prev.startsWith('-') &&
      !prev.startsWith('>') &&
      !prev.startsWith('|') &&
      !/^\d+\.\s/.test(prev) &&
      !/[.!?:]$/.test(prev)
    ) {
      out[out.length - 1] = `${prev} ${line}`;
    } else {
      out.push(line);
    }
  }

  flushSpecs();

  return out
    .join('\n')
    .replace(/\n{3,}/g, '\n\n')
    .trim();
}

function buildSystemPrompt(): string {
  return `You are an expert technical writer helping digitize paper product user manuals into clean, easy-to-reference Markdown guides for a personal home inventory app called Recall.

Rules:
- Preserve EVERY meaningful operating instruction, button/control function, mode, indicator light, safety warning, error code, specification, and troubleshooting step from the source. Do NOT invent specs or instructions that aren't present.
- Format as clean, scannable GitHub-Flavored Markdown:
  - Use clear section headings (\`## Quick Start\`, \`## Controls & Buttons\`, \`## How to Operate\`, \`## Care & Maintenance\`, \`## Troubleshooting\`, \`## Specifications\`, etc. — only include sections supported by the source).
  - Use numbered lists for step-by-step operating sequences.
  - Use Markdown tables for specifications, button legends, indicator lights, or error codes when appropriate.
  - Use blockquotes with bold labels for safety warnings/cautions/tips (e.g., \`> **Warning:** ...\`).
- At the VERY TOP of your response, include a tiny metadata comment block in this exact format (leave values blank if unknown):
<!--META
title: <concise product manual title>
brand: <brand/manufacturer>
model: <model number>
summary: <1-sentence summary of what this manual covers>
source_language: <2-letter ISO code of source text, e.g. en, ja, zh, id, de>
-->
Then output the complete Markdown manual directly below it (do not wrap the entire output in a markdown code fence).`;
}

function buildUserInstruction(input: ManualProcessInput): string {
  const langName = languageDisplayName(input.targetLanguage);
  const translateNote =
    input.targetLanguage === 'original'
      ? 'Keep the manual in its original language.'
      : `Translate ALL content accurately and naturally into ${langName} (keep original product model numbers, button labels printed on the device in parentheses if helpful, e.g., **Power (電源)**).`;

  const hint = input.titleHint ? `Product hint: "${input.titleHint}".\n` : '';

  if (input.mode === 'vision') {
    return `${hint}Read the attached scanned page(s) of this product user manual carefully (including tables, diagrams, button labels, and fine print).
${translateNote}
Convert everything into a clean, well-organized, beautified Markdown manual.`;
  }

  if (input.mode === 'translate') {
    return `${hint}Translate the following Markdown product manual into ${langName}, preserving all Markdown headings, tables, blockquotes, lists, and technical accuracy. Keep device button labels clear.\n\n---\n${input.existingMarkdown ?? ''}`;
  }

  // beautify_text
  return `${hint}The following text was extracted via OCR from a paper user manual (it may have broken line wraps, typos, or messy formatting).
Fix obvious OCR artifacts, organize it cleanly, and beautify it into well-structured Markdown.
${translateNote}

---
${input.rawText ?? input.existingMarkdown ?? ''}`;
}

export function parseAiManualResponse(rawOutput: string): {
  markdown: string;
  suggestedTitle: string | null;
  suggestedBrand: string | null;
  suggestedModelNumber: string | null;
  suggestedSummary: string | null;
  detectedLanguage: string | null;
} {
  let text = rawOutput.trim();
  // Strip outer ```markdown ... ``` fence if model wrapped everything
  const fenced = text.match(/^```(?:markdown|md)?\s*\n([\s\S]*?)\n```\s*$/i);
  if (fenced) text = fenced[1].trim();

  let suggestedTitle: string | null = null;
  let suggestedBrand: string | null = null;
  let suggestedModelNumber: string | null = null;
  let suggestedSummary: string | null = null;
  let detectedLanguage: string | null = null;

  const metaMatch = text.match(/<!--META\s*\n([\s\S]*?)-->\s*/i);
  if (metaMatch) {
    const metaBody = metaMatch[1];
    const extract = (key: string): string | null => {
      const m = metaBody.match(new RegExp(`^${key}:\\s*(.*)$`, 'im'));
      const val = m?.[1]?.trim();
      if (!val || val.toLowerCase() === 'unknown' || val.toLowerCase() === 'n/a' || val === '-' || val === '<unknown>') {
        return null;
      }
      return val;
    };
    suggestedTitle = extract('title');
    suggestedBrand = extract('brand');
    suggestedModelNumber = extract('model');
    suggestedSummary = extract('summary');
    detectedLanguage = extract('source_language');
    text = text.replace(metaMatch[0], '').trim();
  }

  return {
    markdown: text,
    suggestedTitle,
    suggestedBrand,
    suggestedModelNumber,
    suggestedSummary,
    detectedLanguage,
  };
}

async function runGemini(env: Bindings, input: ManualProcessInput): Promise<string> {
  const model = env.GEMINI_MODEL?.trim() || 'gemini-2.5-flash';
  const url = `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(model)}:generateContent?key=${encodeURIComponent(env.GEMINI_API_KEY!)}`;

  const parts: Record<string, unknown>[] = [{ text: buildUserInstruction(input) }];
  if (input.images?.length) {
    for (const img of input.images) {
      parts.push({
        inline_data: {
          mime_type: img.contentType,
          data: bytesToBase64(img.bytes),
        },
      });
    }
  }

  const res = await fetch(url, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({
      system_instruction: { parts: [{ text: buildSystemPrompt() }] },
      contents: [{ role: 'user', parts }],
      generationConfig: { temperature: 0.2, maxOutputTokens: 8192 },
    }),
  });

  if (!res.ok) {
    const errText = await res.text().catch(() => '');
    throw new Error(`Gemini API failed (${res.status}): ${errText.slice(0, 200)}`);
  }

  const json = (await res.json()) as {
    candidates?: { content?: { parts?: { text?: string }[] } }[];
  };
  const output = json.candidates?.[0]?.content?.parts?.map((p) => p.text ?? '').join('') ?? '';
  if (!output.trim()) throw new Error('Gemini returned empty output');
  return output;
}

async function runOpenAiCompatible(env: Bindings, input: ManualProcessInput): Promise<string> {
  const baseUrl = (env.AI_BASE_URL?.trim() || 'https://api.openai.com/v1').replace(/\/+$/, '');
  const model = env.AI_MODEL?.trim() || 'gpt-4o-mini';

  const userContent: Record<string, unknown>[] = [{ type: 'text', text: buildUserInstruction(input) }];
  if (input.images?.length) {
    for (const img of input.images) {
      userContent.push({
        type: 'image_url',
        image_url: {
          url: `data:${img.contentType};base64,${bytesToBase64(img.bytes)}`,
        },
      });
    }
  }

  const res = await fetch(`${baseUrl}/chat/completions`, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      Authorization: `Bearer ${env.AI_API_KEY}`,
    },
    body: JSON.stringify({
      model,
      temperature: 0.2,
      max_tokens: 4096,
      messages: [
        { role: 'system', content: buildSystemPrompt() },
        { role: 'user', content: userContent },
      ],
    }),
  });

  if (!res.ok) {
    const errText = await res.text().catch(() => '');
    throw new Error(`AI API failed (${res.status}): ${errText.slice(0, 200)}`);
  }

  const json = (await res.json()) as {
    choices?: { message?: { content?: string } }[];
  };
  const output = json.choices?.[0]?.message?.content ?? '';
  if (!output.trim()) throw new Error('AI API returned empty output');
  return output;
}

async function runCloudflareAi(env: Bindings, input: ManualProcessInput): Promise<string> {
  const model = (env.CLOUDFLARE_AI_MODEL?.trim() || '@cf/meta/llama-4-scout-17b-16e-instruct') as Parameters<
    Ai['run']
  >[0];

  const userContent: Record<string, unknown>[] = [{ type: 'text', text: buildUserInstruction(input) }];
  if (input.images?.length) {
    for (const img of input.images) {
      userContent.push({
        type: 'image_url',
        image_url: {
          url: `data:${img.contentType};base64,${bytesToBase64(img.bytes)}`,
        },
      });
    }
  }

  const response = (await env.AI!.run(model, {
    messages: [
      { role: 'system', content: buildSystemPrompt() },
      { role: 'user', content: userContent },
    ],
    max_tokens: 4096,
    temperature: 0.2,
  } as Record<string, unknown>)) as
    | { response?: string; choices?: { message?: { content?: string } }[] }
    | string;

  const output =
    typeof response === 'string'
      ? response
      : response.response ?? response.choices?.[0]?.message?.content ?? '';
  if (!output.trim()) throw new Error('Cloudflare Workers AI returned empty output');
  return output;
}

export async function processManualWithAi(env: Bindings, input: ManualProcessInput): Promise<ManualProcessResult> {
  const caps = detectAiCapabilities(env);

  if (caps.available) {
    let rawOutput: string;
    if (caps.provider === 'gemini') {
      rawOutput = await runGemini(env, input);
    } else if (caps.provider === 'openai') {
      rawOutput = await runOpenAiCompatible(env, input);
    } else {
      rawOutput = await runCloudflareAi(env, input);
    }
    const parsed = parseAiManualResponse(rawOutput);
    return {
      markdown: parsed.markdown,
      provider: caps.provider,
      suggestedTitle: parsed.suggestedTitle,
      suggestedBrand: parsed.suggestedBrand,
      suggestedModelNumber: parsed.suggestedModelNumber,
      suggestedSummary: parsed.suggestedSummary,
      detectedLanguage: parsed.detectedLanguage,
    };
  }

  // Fallback when no AI provider is configured
  const fallbackSource = input.rawText?.trim() || input.existingMarkdown?.trim();
  if (fallbackSource) {
    return {
      markdown: beautifyRawTextLocally(fallbackSource, { title: input.titleHint }),
      provider: 'local',
    };
  }

  throw new Error(
    'No server AI engine is configured for direct image scanning. Configure GEMINI_API_KEY, AI_API_KEY, or Cloudflare Workers AI, or use on-device OCR on Android.'
  );
}
