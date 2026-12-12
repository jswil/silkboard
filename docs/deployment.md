# Deployment Setup

One-time setup to connect the pipeline to real hosting. After this, every merge to `main` deploys to
staging automatically, and every GitHub release deploys to production after your approval.

## 1. Accounts you need

| Service                 | Purpose                                     | Cost                                                   |
| ----------------------- | ------------------------------------------- | ------------------------------------------------------ |
| GitHub                  | Code, CI/CD                                 | Free                                                   |
| Supabase                | Database, auth, real-time                   | Free tier to start (two projects: staging, production) |
| Cloudflare              | Web hosting (Pages), DNS, WAF               | Free tier                                              |
| Expo (EAS)              | iOS/Android builds and over-the-air updates | Free tier to start                                     |
| Apple Developer Program | Publish on the App Store                    | Annual fee                                             |
| Google Play Console     | Publish on Google Play                      | One-time fee                                           |
| Sentry                  | Error monitoring                            | Free tier                                              |

## 2. Supabase (do this twice: `silkboard-staging` and `silkboard-prod`)

1. Create the project. Note the **project ref**, **database password**, **URL** and **publishable key**.
2. Auth settings, to match `supabase/config.toml`:
   - Email confirmations on; secure email change on
   - Refresh token rotation on
   - Site URL = the app URL; redirect URLs include `silkboard://auth-callback`
   - Enable Apple and Google providers (milestone M1)
3. Create a personal access token (Account → Access Tokens) for CI.

## 3. Cloudflare Pages

1. Create a Pages project named `silkboard` using **Direct Upload**.
2. Create an API token with only the **Cloudflare Pages: Edit** permission.
3. Attach your domain (for example `silkboard.app` → production, `staging.silkboard.app` → the `staging` branch).

## 4. Expo

1. `cd apps/silkboard && npx eas-cli init` (links the project and writes the project id into `app.json`).
2. Create an access token for CI (expo.dev → Account → Access tokens).
3. `npx eas-cli credentials` to let EAS manage iOS and Android signing keys.

## 5. GitHub

**Branch protection on `main`:** require pull requests, require these checks to pass — _Lint, typecheck,
test, build_, _Database migrations and security tests_, _Secret scan_, _Semgrep security rules_,
_Dependency audit_, _CodeQL_ — and block force pushes.

**Enable:** Dependabot alerts and security updates, secret scanning with push protection,
private vulnerability reporting.

**Environments:** create `staging` and `production`. On `production`, add yourself as a required reviewer
and restrict it to release tags.

| Name                       | Type     | staging                         | production              |
| -------------------------- | -------- | ------------------------------- | ----------------------- |
| `SUPABASE_ACCESS_TOKEN`    | secret   | token                           | token                   |
| `SUPABASE_DB_PASSWORD`     | secret   | staging DB password             | prod DB password        |
| `CLOUDFLARE_API_TOKEN`     | secret   | token                           | token                   |
| `EXPO_TOKEN`               | secret   | token                           | token                   |
| `SUPABASE_PROJECT_REF`     | variable | staging ref                     | prod ref                |
| `EXPO_PUBLIC_SUPABASE_URL` | variable | staging URL                     | prod URL                |
| `EXPO_PUBLIC_SUPABASE_KEY` | variable | staging publishable key         | prod publishable key    |
| `CLOUDFLARE_ACCOUNT_ID`    | variable | account id                      | account id              |
| `PAGES_PROJECT`            | variable | `silkboard`                     | `silkboard`             |
| `PAGES_BRANCH`             | variable | `staging`                       | `main`                  |
| `APP_URL`                  | variable | `https://staging.silkboard.app` | `https://silkboard.app` |
| `EAS_CHANNEL`              | variable | `preview`                       | `production`            |

When every value above is in place, add a **repository** variable `DEPLOY_ENABLED` = `true`
(Settings → Secrets and variables → Actions → Variables). Until then, deploys are skipped.

## How releases work

1. Open a pull request → all checks run, plus CodeQL.
2. Merge → staging gets the new database migrations, web build and an over-the-air mobile update;
   then an OWASP ZAP scan runs against staging.
3. Publish a GitHub release (e.g. `v0.2.0`) → you approve → the same steps run against production.
4. Native changes (new native modules, app.json native config) → run **Mobile store release**
   manually to build and submit new binaries.

**Rolling back:** web — redeploy the previous release from Cloudflare Pages; mobile — `eas update:republish`
the previous update; database — write a new forward migration (never edit an applied one).
