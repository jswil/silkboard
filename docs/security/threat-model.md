# Silkboard Threat Model

_Version 1 — 2026-12-12. Review at every milestone and before launch._

## What we protect

| Asset                                                    | Why it matters                                                                                     |
| -------------------------------------------------------- | -------------------------------------------------------------------------------------------------- |
| Board content (titles, cards, descriptions, attachments) | Private to the people a board is shared with. Can include personal plans, work details, addresses. |
| Accounts and sessions                                    | Taking over an account exposes every board the person belongs to.                                  |
| Membership and invites                                   | Control who can see a board.                                                                       |
| Email addresses                                          | Personal data; must not leak between users.                                                        |
| Deployment credentials                                   | Supabase, Cloudflare, Expo, Apple and Google keys can take over the whole service.                 |

## Who might attack

- **Curious or malicious users** with a normal account, trying to read or change boards they weren't invited to.
- **Former members** keeping access after removal.
- **Outsiders** guessing invite links, abusing sign-up/email, or running automated scans.
- **Supply-chain attackers** via compromised npm packages or GitHub Actions.
- **Someone with a stolen or unlocked phone.**

## Trust boundaries

```
 App (web / iOS / Android)  ──HTTPS──>  Supabase (Auth, PostgREST, Realtime, Storage)  ──>  Postgres + RLS
        ^ untrusted                         ^ enforces identity                             ^ enforces permissions
```

The app is **untrusted**. Anything it sends can be forged. Every permission decision is made in Postgres by row-level security (RLS) and `SECURITY DEFINER` functions, never in app code.

## Threats and controls (STRIDE)

| #   | Threat                                              | Control                                                                                                                                                                                               | Verified by                                           |
| --- | --------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------- |
| S1  | Account takeover via weak or reused passwords       | No passwords: email magic links, passkeys, Sign in with Apple/Google. Optional TOTP / passkey MFA.                                                                                                    | Auth config (`supabase/config.toml`, dashboard)       |
| S2  | Stolen session token                                | 1-hour access tokens; rotating refresh tokens with reuse detection; tokens in Keychain/Keystore on mobile; strict CSP on web; sign-out-everywhere.                                                    | `chunkedStorage` tests; CSP check in CI; ZAP scan     |
| S3  | Invite link guessing or reuse                       | 256-bit random tokens; only SHA-256 hash stored; single use; expire ≤ 7 days; revocable; same error for every failure; 20 invites/hour per user.                                                      | `rls.test.sql`                                        |
| T1  | Editing a board you don't belong to                 | RLS on every table; default deny; viewers read-only.                                                                                                                                                  | `rls.test.sql` (non-member, viewer, editor cases)     |
| T2  | Moving a card/list to another board, changing owner | `board_id` and `owner_id` immutable via triggers; composite FK ties card → list → board.                                                                                                              | `rls.test.sql`                                        |
| T3  | Granting yourself a higher role                     | Members can't insert themselves; only owner changes roles; owner role can't be granted or removed.                                                                                                    | `rls.test.sql`                                        |
| T4  | Malicious package or Action in the build            | Lockfile enforced (`--frozen-lockfile`); `pnpm audit`; dependency review on PRs; Actions pinned to commit SHAs; Dependabot; harden-runner.                                                            | CI                                                    |
| R1  | Owner can't tell who changed sharing                | Audit log of board creation, invites, membership changes; written only by the database.                                                                                                               | `rls.test.sql`                                        |
| I1  | Reading another user's boards or emails             | RLS select policies; profiles visible only to yourself and co-members; emails stay in `auth.users`, never exposed.                                                                                    | `rls.test.sql`                                        |
| I2  | XSS via card Markdown or links                      | Markdown rendered without raw HTML (enforced when Markdown rendering lands in M2); only `http`, `https`, `mailto` links clickable; no `dangerouslySetInnerHTML` (lint rule); CSP `script-src 'self'`. | `core-security` tests; ESLint; CI inline-script check |
| I3  | Secrets leaked in the app or repo                   | Only public `EXPO_PUBLIC_*` values in the app; app refuses to start with a secret key; secret scanning on every push; secrets only in GitHub environments.                                            | `env` tests; TruffleHog                               |
| I4  | Data left behind after account deletion             | `on delete cascade` from `auth.users` through boards, memberships, content. Android backups disabled.                                                                                                 | `rls.test.sql`                                        |
| D1  | Sign-up / email abuse, brute force                  | Supabase auth rate limits; Cloudflare WAF and bot protection; CAPTCHA on sign-up if abuse appears.                                                                                                    | Config; monitoring                                    |
| D2  | Huge payloads                                       | Length limits as DB `CHECK` constraints; 10 MiB attachment cap; API row cap 1000.                                                                                                                     | `rls.test.sql`; config                                |
| E1  | `SECURITY DEFINER` function hijack                  | Every definer function sets `search_path = ''`; `EXECUTE` revoked from `PUBLIC`/`anon`.                                                                                                               | Structural test in `rls.test.sql`; `supabase db lint` |
| E2  | Compromised CI deploys to production                | Production environment needs manual approval; least-privilege tokens per environment; `persist-credentials: false`.                                                                                   | GitHub settings                                       |

## Not yet covered (planned)

- Attachments and Storage policies (milestone M4)
- End-to-end encrypted boards (v2, opt-in)
- Ownership transfer
- External penetration test (before public launch, M5)
- Abuse reporting for shared content
