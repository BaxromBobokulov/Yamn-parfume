<!-- The Next.js agent-rules block ("This is NOT the Next.js you know ...") is written and
     re-added at the top of this file by `next dev`. Keep it. Do not delete or edit it, and do
     not edit anything below to work around it. Our project spec starts at the heading below. -->

# Perfume Catalog Site — Project Spec

> Single source of truth for the product and its rules. Read it fully before every task.
> If a request conflicts with this file, stop and ask.
> For Next.js 16 APIs, the docs in `node_modules/next/dist/docs/` win over memory.

## 1. Product

A perfume **catalog** website for a single shop (client project).

- Visitors browse perfumes, filter them, and open a perfume page with photos and details.
- **No cart, no checkout, no payments, no user accounts for visitors.**
- Every "Buy / Order" button opens a Telegram chat with the shop owner's **personal account**, with a pre-filled message naming the perfume.
- The shop owner manages the catalog through a password-protected **admin panel** (`/admin`): add, edit, hide, delete perfumes and upload photos.
- The UI is in **Uzbek (Latin script)**. All user-facing strings live in one dictionary file so Russian can be added later.

Placeholders to be filled by the developer (do not invent values):
- `SHOP_NAME` — brand name of the shop
- `TELEGRAM_USERNAME` — owner's Telegram username, without `@`
- `SITE_URL` — production URL

Planned later (do **not** build now, but don't block them):
- Online payment via Click / Payme for a single perfume ("buy now", no cart) — Route Handler for the webhook + `orders` table.
- Discounts (`old_price`), non-gender categories, multiple volumes per perfume, note images, Russian language.

## 2. Stack (fixed — do not substitute)

| Layer | Choice |
|---|---|
| Framework | Next.js 16, **App Router**, React 19 Server Components, Turbopack, `cacheComponents: true` |
| Language | TypeScript, `strict: true` |
| Styling | Tailwind CSS |
| UI primitives | shadcn/ui (only components actually used) |
| Data + Auth + Files | Supabase (Postgres, Auth, Storage) via `@supabase/ssr` and `@supabase/supabase-js` |
| Forms / validation | `react-hook-form` + `zod` (one zod schema shared by form and server action) |
| Image upload prep | `browser-image-compression` (client side, before upload) |
| Tests | Vitest for pure logic |
| Hosting | Vercel |
| Package manager | npm |

**There is no custom backend server.** No NestJS, no Express, no separate API project. Server-side logic lives only in Next.js Server Components, Server Actions and Route Handlers.

## 3. Hard constraints

1. Never expose `SUPABASE_SERVICE_ROLE_KEY` to the client. Prefer not to use it at all; RLS + the logged-in admin session must be enough.
2. Security is enforced by **Postgres RLS**, not by hiding UI. Assume anyone can call Supabase directly with the publishable (public) key.
3. Public signup is disabled. Admins are created manually in the Supabase dashboard.
4. No cart, checkout, payment, or visitor-account features — even if they seem like an "improvement".
5. Public pages must be server-rendered/static (SEO). Do not fetch catalog data client-side with `useEffect`.
6. Prices are stored as integers in UZS (no floats). `null` price = show "Narxini so'rang".
7. Keep dependencies minimal. Ask before adding any library not listed above.
8. No secrets in the repo. `.env.local` is git-ignored; `.env.example` lists every variable with empty values.

## 4. Data model

### `public.perfumes`

| column | type | notes |
|---|---|---|
| `id` | `uuid` PK default `gen_random_uuid()` | |
| `slug` | `text` unique not null | generated from brand + name, kebab-case, latin only |
| `name` | `text` not null | e.g. "Sauvage" |
| `brand` | `text` not null | e.g. "Dior" |
| `description` | `text` | plain text, line breaks preserved |
| `gender` | `text` not null check in (`'male'`,`'female'`,`'unisex'`) | |
| `notes_top` | `text[]` default `'{}'` | fragrance notes |
| `notes_middle` | `text[]` default `'{}'` | |
| `notes_base` | `text[]` default `'{}'` | |
| `volume_ml` | `integer` | nullable |
| `price` | `integer` | UZS, nullable |
| `images` | `text[]` default `'{}'` | Storage object paths, first = cover |
| `in_stock` | `boolean` default `true` | |
| `is_published` | `boolean` default `true` | hidden from public when false |
| `is_featured` | `boolean` default `false` | shown on home page |
| `sort_order` | `integer` default `0` | |
| `created_at` | `timestamptz` default `now()` | |
| `updated_at` | `timestamptz` default `now()` | updated by trigger |

Indexes: `slug` (unique), `brand`, `is_published`.

### `public.admins`

| column | type |
|---|---|
| `user_id` | `uuid` PK references `auth.users(id)` on delete cascade |
| `created_at` | `timestamptz` default `now()` |

Helper: `public.is_admin()` — `security definer`, returns true if `auth.uid()` exists in `admins`.

### RLS policies

- `perfumes`
  - `select` for `anon, authenticated`: `is_published = true OR public.is_admin()`
  - `insert`, `update`, `delete`: `public.is_admin()`
- `admins`
  - `select`: `user_id = auth.uid()` (admin can check own row); no insert/update/delete from clients.

### Storage

- Bucket `perfume-images`, **public read**.
- Upload / update / delete on `storage.objects` for this bucket only when `public.is_admin()`.
- Object path: `perfumes/{perfume_id}/{random}.webp`.
- When a perfume is deleted, its images are deleted too (in the same server action).

All schema, RLS and storage policies live in `supabase/migrations/*.sql` — never only in the dashboard.

## 5. Routes

### Public
| Route | Content |
|---|---|
| `/` | Hero, gender category strip (3 genders), featured perfumes, 2 promo banners, short "how to order" (via Telegram), contacts — layout per `design/home.png` |
| `/aksiyalar` | Static promotions page (text from client) |
| `/biz-haqimizda` | Static about page (text from client) |
| `/catalog` | Grid of published perfumes. Filters: brand, gender, in stock. Sort: newest, price asc/desc. Filters live in URL search params. |
| `/perfume/[slug]` | Photo gallery, brand, name, gender, notes (top/middle/base), volume, price, stock status, **Telegram order button**, related perfumes (same brand or gender) |
| `not-found` | Friendly 404 in Uzbek |

### Admin (all behind auth)
| Route | Content |
|---|---|
| `/admin/login` | Email + password (Supabase Auth) |
| `/admin` | Table of all perfumes (published and hidden), search by name/brand, quick toggles for published / in stock / featured |
| `/admin/perfumes/new` | Create form |
| `/admin/perfumes/[id]` | Edit form + delete (with confirm dialog) |

Admin protection: `src/proxy.ts` (Next.js 16 name for middleware) refreshes the Supabase session and redirects unauthenticated users from `/admin/*` to `/admin/login`. Every admin Server Action re-checks the session server-side. A logged-in non-admin user sees "Ruxsat yo'q".

## 6. Telegram order button

- Built by one pure function in `lib/telegram.ts`: `buildTelegramOrderUrl(perfume, siteUrl)`.
- Format: `https://t.me/{TELEGRAM_USERNAME}?text={encodeURIComponent(message)}`
- Message (Uzbek): `Assalomu alaykum! Men "{brand} {name}"{ volume ? ` ${volume} ml` : ""} atiriga qiziqyapman.\n{siteUrl}/perfume/{slug}`
- Opens in a new tab (`target="_blank" rel="noopener noreferrer"`).
- If the pre-filled text does not appear on a given Telegram client, the link must still open the chat — this is acceptable.
- Unit-tested with Vitest (encoding, missing volume, Uzbek apostrophes `o'`, `g'`).

## 7. Caching / revalidation

The project runs with `cacheComponents: true` (Next.js 16). Route segment config such as `export const revalidate` / `export const dynamic` is **not** used. Follow the official Next.js 16 caching docs; if unsure about an API, check the docs before writing code.

- All catalog read functions in `src/lib/data/perfumes.ts` use `"use cache"` + `cacheTag("perfumes")` (and `cacheTag("perfume:" + slug)` for single perfume reads) + a `cacheLife` profile (e.g. `"hours"`).
- After every admin create/update/delete/toggle, the server action invalidates the `"perfumes"` tag (and the affected `perfume:{slug}` tags, old and new slug if it changed) with the Next.js 16 tag invalidation API for server actions.
- Anything that reads cookies or the session (admin pages) is dynamic and must sit inside a `<Suspense>` boundary.
- Result: public pages are fast and cached; admin changes show up on the public site immediately, without a redeploy.

## 8. Images

- Client side before upload: compress to max 1600px on the long side, WebP, quality ~0.8.
- Max 6 images per perfume. Admin can reorder (first = cover) and delete.
- Render with `next/image`; configure `images.remotePatterns` for the Supabase Storage host.
- Every `<Image>` has a meaningful `alt` (`{brand} {name}`).

## 9. SEO

- `generateMetadata` per perfume: title `{brand} {name} — {SHOP_NAME}`, description from first ~150 chars of description, Open Graph image = cover photo.
- `app/sitemap.ts` (all published perfume pages + static pages), `app/robots.ts` (disallow `/admin`).
- JSON-LD `Product` on perfume pages (name, brand, image, offers with price in UZS when price exists and availability from `in_stock`).
- `<html lang="uz">`.

## 10. UI / design

The visual source of truth is the `design/` folder (see §14). Match it as closely as possible; where the design conflicts with this spec, **the spec wins** (e.g. the design shows a cart — we have none).

Decisions that override the design:
- **No cart.** Remove the header cart icon. The bag button on perfume cards becomes the Telegram order button (§6).
- **Favorites (heart)** are kept, stored only in the browser (`localStorage`, key `yumn:favorites`, array of perfume ids). No accounts, no DB. Header heart shows the count. Wrap storage access in try/catch; render the count only after hydration.
- **No discounts yet.** No `-20%` badges, no crossed-out old price. (Planned later: `old_price` column.)
- **Categories = genders only** for now: female, male, unisex. The other design categories (premium brands, accessories, promotions) come later.
- **Top bar** texts: "Original mahsulotlar", "Bepul yetkazib berish — 500 000 so'mdan", "24/7 qo'llab-quvvatlash" (from `uz.ts`).
- Hero slider: **one slide** for now; keep the component able to take more slides later.

Perfume page (`design/perfume-page.png`) — overrides:
- Replace "Savatga qo'shish", the quantity stepper and "Bir bosishda xarid qilish" with **one primary button: "Telegram orqali buyurtma berish"** (§6). Build it as a single `OrderButton` component so it can later switch to online payment without touching the page.
- **No stars, ratings or review counts.** There is no review system; never show made-up numbers.
- **One volume per perfume**: show "100 ml" as plain text, no volume dropdown.
- Fragrance notes: three cards (Yuqori / O'rta / Asosiy notalar) with **text only**, no note images in v1.
- Info strip: "Tez yetkazib berish", "Original mahsulot", "24/7 qo'llab-quvvatlash". No "Xavfsiz to'lov" until payment exists.
- "Sizga yoqishi mumkin" = related perfumes (same gender, then same brand), max 8, horizontal scroll.
- Breadcrumb: Bosh sahifa > Katalog > {gender} > {brand} {name}.

General rules:
- Mobile first — most visitors come from Instagram/Telegram links on phones.
- Text, buttons, cards, prices, headings are **code**, never baked into images.
- Price format: `1 250 000 so'm` (space as thousands separator) via `lib/format.ts`.
- Gender labels: `Ayollar parfyumeriyasi`, `Erkaklar parfyumeriyasi`, `Uniseks parfyumeriya`.
- Out of stock: badge `Sotuvda yo'q`; Telegram button text changes to `Buyurtma berish (oldindan)`.
- All strings in `lib/i18n/uz.ts`. No hard-coded Uzbek text inside components.
- Loading states (`loading.tsx`) and error states (`error.tsx`) for catalog and admin.
- Fonts and exact colors: use the values given by the developer in the task; until then use CSS variables in `globals.css` so they can be swapped in one place.

## 11. Folder structure

All source code lives under `src/` (import alias `@/*` → `src/*`). Config files, `supabase/` and `public/` stay in the project root.

```
src/app/
  (public)/
    page.tsx
    catalog/page.tsx
    perfume/[slug]/page.tsx
  admin/
    login/page.tsx
    page.tsx
    perfumes/new/page.tsx
    perfumes/[id]/page.tsx
    actions.ts            # server actions (create/update/delete/toggle/upload helpers)
  sitemap.ts
  robots.ts
  layout.tsx
  not-found.tsx
components/
  catalog/                # PerfumeCard, Filters, Gallery, TelegramButton ...
  admin/                  # PerfumeForm, ImageUploader, PerfumesTable ...
  ui/                     # shadcn components
lib/
  supabase/
    server.ts             # createServerClient (cookies)
    client.ts             # createBrowserClient
    proxy.ts              # session refresh helper
  data/perfumes.ts        # all read queries (server only)
  validation/perfume.ts   # zod schema shared by form + action
  telegram.ts
  format.ts
  slug.ts
  i18n/uz.ts
types/
  database.ts             # generated: supabase gen types typescript
supabase/
  migrations/
src/proxy.ts            # Next.js 16 proxy (formerly middleware)
.env.example
```

## 12. Environment variables

```
NEXT_PUBLIC_SUPABASE_URL=
NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY=   # Supabase publishable key (sb_publishable_...), replaces the old anon key
NEXT_PUBLIC_SITE_URL=
NEXT_PUBLIC_TELEGRAM_USERNAME=
NEXT_PUBLIC_SHOP_NAME=
```

## 13. Build phases

Work strictly phase by phase. Finish, verify, and report each phase before starting the next.

| # | Phase | Done when |
|---|---|---|
| 0 | Scaffold: Next.js + TS strict + Tailwind + shadcn init + npm + Vitest + folder structure + `.env.example` | `npm run build` and `npm run test` pass on an empty app |
| 1 | Supabase: migration (tables, trigger, `is_admin()`, RLS, storage bucket + policies), clients in `lib/supabase/*`, generated types | Migration applies cleanly; anon can read only published rows; anon insert is rejected |
| 2 | Public catalog: `/`, `/catalog` with filters/sort in URL, `PerfumeCard`, formatting helpers | Pages render from real DB data, static, mobile-friendly |
| 3 | Perfume page: gallery, details, notes, related, Telegram button + tests for `telegram.ts` | Button opens correct chat with correct text |
| 4 | Admin auth: login page, `src/proxy.ts`, `is_admin` check, logout | Non-logged-in → redirected; non-admin → "Ruxsat yo'q" |
| 5 | Admin CRUD: table, create/edit form, toggles, delete, image upload/reorder/delete, cache tag invalidation | Change in admin appears on public site without redeploy |
| 6 | SEO: metadata, OG, sitemap, robots, JSON-LD | Lighthouse SEO ≥ 95 on perfume page |
| 7 | Polish + deploy: loading/error states, 404, accessibility pass, Vercel env vars, production check | Live on Vercel, Lighthouse Performance ≥ 90 mobile on `/catalog` |

## 14. Assets (fixed file names)

Use exactly these paths. If a file is missing, use a neutral placeholder and list it in the report — never invent or generate a replacement image.

Site assets (`public/images/`):

| Asset | Path |
|---|---|
| Hero background, desktop (no text, no bottle) | `public/images/hero/hero-bg-desktop.webp` |
| Hero background, mobile (portrait) | `public/images/hero/hero-bg-mobile.webp` |
| Hero bottle (transparent) | `public/images/hero/hero-bottle.png` |
| Logo, dark | `public/images/brand/logo.svg` |
| Logo, light (for dark backgrounds) | `public/images/brand/logo-light.svg` |
| Favicon (Next.js file convention) | `src/app/icon.svg` |
| Gender icons | `public/images/icons/gender-female.svg`, `gender-male.svg`, `gender-unisex.svg` |
| Sparkle icon | `public/images/icons/sparkle.svg` |
| Decorative flowers (left of featured section) | `public/images/decor/flowers-left.png` |
| Flower branch (light promo banner) | `public/images/decor/flower-branch.png` |
| Dark promo banner background (no text) | `public/images/banners/promo-dark-bg.webp` |

Design references (`design/`, project root — reference only, never imported or served):

| Reference | Path |
|---|---|
| Home page | `design/home.png` |
| Perfume card | `design/perfume-card.png` |
| Perfume page | `design/perfume-page.png` (if present) |
| Catalog page | `design/catalog.png` (if present) |
| Sample perfume photos (for seeding/dev) | `design/sample-perfumes/{name}-{brand}.webp` |

New references follow `design/{page-or-component}.png`.

Perfume photos on the live site come from the admin panel (Supabase Storage, §8), not from `public/`.

## 15. Definition of done (every task)

- `npm run lint`, `npm run typecheck` (`tsc --noEmit`), `npm run test`, `npm run build` all pass.
- No `any`, no `@ts-ignore` without a written reason.
- No secrets committed.
- Short report: what changed, files touched, how it was verified, open questions.