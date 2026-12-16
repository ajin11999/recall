export type Bindings = {
  DB: D1Database;
  PHOTOS: R2Bucket;
  /** Optional Cloudflare Workers AI binding for manual OCR, translation & Markdown beautification */
  AI?: Ai;
  /** Secret: HMAC key for session tokens */
  SESSION_SECRET: string;
  /** Secret: "pbkdf2:<iterations>:<saltB64>:<hashB64>", generate with scripts/hash-password.mjs */
  PASSWORD_HASH: string;
  /** Optional secret: Google Gemini API key (preferred for high-accuracy multimodal manual OCR/translation) */
  GEMINI_API_KEY?: string;
  /** Optional override for Gemini model (default: gemini-2.5-flash) */
  GEMINI_MODEL?: string;
  /** Optional secret: OpenAI-compatible API key */
  AI_API_KEY?: string;
  /** Optional OpenAI-compatible base URL (default: https://api.openai.com/v1) */
  AI_BASE_URL?: string;
  /** Optional OpenAI-compatible model name (default: gpt-4o-mini) */
  AI_MODEL?: string;
  /** Optional Cloudflare Workers AI model override (default: @cf/meta/llama-4-scout-17b-16e-instruct) */
  CLOUDFLARE_AI_MODEL?: string;
};

export type App = { Bindings: Bindings };
