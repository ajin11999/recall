# Recall

<img src="./app/assets/images/logo.jpg" alt="Recall Logo" width="110" style="border-radius: 24px;"/>

*Own less. Know more. Keep it lasting.*

**Philosophy:** Recall is an anti-consumerism companion. By keeping track of what you already own, organizing where everything lives, archiving paper product manuals so you don't discard products just because you forgot how to operate them, and caring for your belongings with timely maintenance reminders, you make what you own last longer and avoid unnecessary purchases. The logo reflects this anti-consumerism stance.

- **`server/`** — Cloudflare Worker (Hono + TypeScript), D1 (SQLite) for inventory & manuals, R2 for item photos & scanned manual pages, plus optional AI vision/translation (Cloudflare Workers AI free tier, Gemini API, or OpenAI-compatible API).
- **`app/`** — Flutter client (Android + Web) with Light/Dark editorial theme, on-device Android ML Kit OCR, rich Markdown manual reader & editor, and local maintenance notifications.

## Features

- **Personal Inventory & Wishlist** — Track owned items, consumables with quick stock steppers & low-stock alerts, serial numbers, warranties, and an intentional wishlist.
- **True Recall Natural Search** — Search naturally with queries like `drill in garage #tools` or filter by location (including sub-locations), labels, manuals, and archived items.
- **Manual Books Database** — Never lose a paper user manual again:
  - Photograph paper manual pages directly with your camera or import from gallery.
  - Original high-resolution scans are archived in R2 with a pinch-to-zoom page flipbook.
  - **OCR + Translate + Beautify to Markdown**: Extract instructions, button legends, safety warnings, and specs into clean, searchable Markdown — translated into your preferred language (powered by Cloudflare Workers AI, Gemini Vision, OpenAI-compatible Vision, or offline Android ML Kit OCR + local Markdown formatter).
  - Full-text search across manual titles, brands, model numbers, linked items, and Markdown instructions.
  - Link manuals directly to items in your inventory or keep standalone manuals.
- **Spatial Locations** — Nested rooms, shelves, drawers, and containers with recursive item counts.
- **Care & Maintenance Reminders** — Recurring maintenance schedules with local phone notifications and completion history logs with cost tracking.

## Server

```sh
cd server
npm install
npm run migrate:local          # apply D1 migrations locally (0001–0005)
npm run dev                    # wrangler dev on http://localhost:8787
```

Dev login password is `recall-dev` (see `.dev.vars`, gitignored).

### Deploy

```sh
npx wrangler login
npx wrangler d1 create recall            # paste database_id into wrangler.jsonc
npx wrangler r2 bucket create recall-photos
npm run migrate:remote
node scripts/hash-password.mjs '<your-password>' | npx wrangler secret put PASSWORD_HASH
npx wrangler secret put SESSION_SECRET   # any long random string
npm run deploy
```

### Optional AI Configuration (for Manual OCR, Translation & Markdown Beautification)

`wrangler.jsonc` includes Cloudflare's `"ai"` binding (`@cf/meta/llama-4-scout-17b-16e-instruct`) out of the box on Cloudflare's free tier (10,000 neurons/day).

For even higher accuracy on multi-page manuals, complex diagrams, and multi-language translation, you can optionally configure a Gemini or OpenAI-compatible API key as a Worker secret (provider priority: **Gemini → OpenAI-compatible → Cloudflare Workers AI → local formatter**):

```sh
# Option A: Google Gemini API (recommended, default model: gemini-2.5-flash)
npx wrangler secret put GEMINI_API_KEY

# Option B: Any OpenAI-compatible Vision endpoint
npx wrangler secret put AI_API_KEY
# Optional overrides in wrangler.jsonc vars or secrets: AI_BASE_URL, AI_MODEL
```

### Redeploy

From the project root:

```sh
bun run server:deploy
```

This applies any new D1 migrations (including `0005_manuals.sql`) to the remote database and deploys the Worker.

## API

All endpoints under `/api` require `Authorization: Bearer <token>` except login (media GETs also accept `?token=` for image widgets).

| Method | Path | Notes |
|---|---|---|
| POST | `/api/auth/login` | `{password}` → `{token}` (30-day expiry) |
| GET | `/api/capabilities` | server version & active AI engine capabilities |
| GET | `/api/stats` | inventory, consumables, maintenance & manuals summary |
| GET/POST | `/api/items` | list: `?q=&location_id=&include_sublocations=&label_id=&has_manual=&sort=&page=&per_page=` |
| GET/PUT/DELETE | `/api/items/:id` | detail includes labels, photos, schedules, linked manuals |
| PUT | `/api/items/bulk-move`, `/bulk-archive` | chunked bulk operations |
| POST | `/api/items/:id/consume`, `/restock`, `/mark-bought` | atomic stock adjustments & wishlist conversion |
| GET/POST | `/api/locations`, `/api/labels` | plus PUT/DELETE `/:id` |
| POST | `/api/items/:id/photos` | raw raster image (`image/*`, non-SVG), ≤10 MB |
| GET/DELETE | `/api/photos/:id` | streams from R2 |
| GET/POST | `/api/items/:id/maintenance` | schedules for an item |
| PUT/DELETE | `/api/maintenance/:id` | |
| POST | `/api/maintenance/:id/complete` | `{completed_at?, notes?, cost?}` — logs + advances due date |
| GET | `/api/maintenance/:id/logs` | completion history (`DELETE /api/maintenance-logs/:id`) |
| GET | `/api/maintenance-upcoming?days=60` | feed for client notification scheduling |
| GET/POST | `/api/manuals` | list/search Manual Books: `?q=&item_id=&language=&page=&per_page=` |
| GET/PUT/DELETE | `/api/manuals/:id` | manual detail including original scanned pages |
| POST | `/api/manuals/:id/pages` | upload scanned manual page image to R2 (≤10 MB) |
| PUT | `/api/manuals/:id/pages/reorder` | reorder scanned pages |
| GET/PUT/DELETE | `/api/manual-pages/:id` | fetch page image, save OCR text, or delete page |
| POST | `/api/manuals/:id/process` | AI Vision OCR / translate / Markdown beautifier (`vision` \| `beautify_text` \| `translate`) |

## Flutter app

```sh
cd app
flutter pub get
flutter run           # Android device/emulator
flutter run -d chrome # web
```

The server URL and password are entered on the login screen at runtime (stored in secure storage), so no build-time configuration is needed.

### Testing

```sh
# Server typecheck + unit & SQLite integration tests
npm run server:typecheck
npm run server:test

# Flutter static analysis + unit & widget tests
npm run app:analyze
npm run app:test
```

### Automated Release (GitHub Actions)

Tagging and pushing a `v*` tag automatically runs `flutter test`, builds split release APKs per ABI, and attaches them to a GitHub Release:

```sh
git tag -a v2.0.0 -m "Release v2.0.0"
git push origin v2.0.0
```
