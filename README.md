# Silkboard

Free, private boards for everything you're working on — on the web, iOS and Android, from one codebase.

Part of the Headless SaaS program. Silkboard is the foundation app: its shared packages
(`packages/*`) are reused by the apps that follow.

## Repository layout

```
apps/silkboard/          Expo app (web, iOS, Android) — routes in src/app
packages/core-security/  Shared validation and safety helpers
supabase/migrations/     Database schema, row-level security, functions
supabase/tests/          Database security tests
scripts/db/              Test runner and local Supabase stub
docs/                    Threat model, deployment setup
.github/                 CI/CD workflows, Dependabot
```

## Getting started

Requirements: Node 22, pnpm 10, and (for the full backend) Docker + the Supabase CLI.

```bash
pnpm install
pnpm dev            # start the app; press w for web, i for iOS simulator, a for Android
```

Local backend:

```bash
supabase start                      # runs Postgres, Auth, Realtime locally and applies migrations
cp apps/silkboard/.env.example apps/silkboard/.env.local   # fill in values printed by supabase start
```

## Checks

```bash
pnpm format:check && pnpm lint && pnpm typecheck && pnpm test && pnpm build:web

# Database security tests
DATABASE_URL=postgresql://postgres:postgres@127.0.0.1:54322/postgres scripts/db/test.sh
# ...or against any plain Postgres 15+ without Supabase:
DATABASE_URL=postgresql://postgres@localhost/postgres scripts/db/test.sh --plain
```

## Contributing

All changes go through pull requests. CI must pass. Database changes are new migration files only —
never edit one that has been applied. Every new table needs RLS policies and tests in
`supabase/tests/`.

Security issues: see [SECURITY.md](SECURITY.md). Deployment: see [docs/deployment.md](docs/deployment.md).
