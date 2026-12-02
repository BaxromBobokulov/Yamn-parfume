# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

@AGENTS.md

AGENTS.md is the product spec. This file holds working rules and decisions that AGENTS.md does not state. When a phase is finished, add an "Architecture (as built)" section here that describes the code as it actually is.

## Commands

```
npm run dev          # Next dev server (also re-adds the Next.js agent-rules block at the top of AGENTS.md — leave it in place)
npm run build
npm run lint
npm run typecheck    # tsc --noEmit
npm run test         # vitest run
npm run db:types     # regenerate src/types/database.ts from the live project (needs `npx supabase login` once)
```

Run tests from PowerShell, not Git Bash. Git Bash hands Node a lowercase `d:\` cwd, and every Vitest suite then fails with `Cannot read properties of undefined (reading 'config')`. PowerShell works, including VS Code's PowerShell terminal.

## Working rules

1. Never start the next phase without the developer's go-ahead.
2. Before writing code, give a 3–7 bullet plan and the list of files you will touch.
3. For bugs, explain the cause first, then change code.
4. No drive-by refactors or renames.

Only the developer does these (ask, don't attempt): creating the Supabase project, disabling signups, creating the admin user and its `admins` row, applying migrations to the live project, Vercel env vars and domains, filling `SHOP_NAME` / `TELEGRAM_USERNAME` / `SITE_URL`.

## Decisions beyond AGENTS.md

- The service role / secret key is never used in this app, not even server-side.
- A new table or bucket without RLS policies in the same migration is a bug.
- Pages and components never call Supabase directly. Reads go through `src/lib/data/perfumes.ts`, which maps DB rows to the app's `Perfume` type, so components never see raw column names.
- Public catalogue pages must not read `cookies()` / `headers()` / the session anywhere in their tree; that makes them dynamic and disables caching. If a public page needs the session, fetch it from a client component after hydration.
- `src/proxy.ts` matcher skips static assets and must stay narrow. It is not the only admin check; Server Actions re-check.

## Next.js 16 notes

- Route `params` and `searchParams` are Promises and must be awaited.
- `PageProps<"/route">` / `LayoutProps<"/route">` are generated types; they exist only after `next dev` or `next build` has run.
