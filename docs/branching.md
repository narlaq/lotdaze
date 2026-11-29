# Branching — dev / UAT / production

Same model as Rec'd It. Three long-lived branches, each tied to an environment:

```
feature/* ──▶ develop ──▶ uat ──▶ main
                (dev)      (UAT)   (prod)
```

| Branch | Environment | Database | Web app | Rule |
|---|---|---|---|---|
| `develop` | dev | CI's throwaway Postgres; local Postgres for you | Cloudflare preview URL | Default branch. Every change lands here first, by PR |
| `uat` | UAT (the alpha) | the current Supabase project (`patqhjoxxicpmohrepfu`) | `lotdaze.recd-it.app` | Promote from `develop` when a slice is ready to try for real |
| `main` | production | none yet; `deploy-prod` skips until one exists | none yet | Promote from `uat` after sign-off; tag releases |

## Everyday flow

1. Branch from `develop`: `git switch develop && git pull && git switch -c feature/<slug>`.
2. Open a PR into `develop` (the default). CI runs the migrations + scenario test and the web build.
   Merge when green.
3. **Promote to UAT:** open a PR `develop → uat` and merge it (or fast-forward:
   `git push origin develop:uat`). Pushing `uat` deploys:
   - the database: `deploy-uat` in `.github/workflows/database.yml` runs `supabase db push` against
     the UAT project after the tests pass (only migrations not applied yet);
   - the web app: Cloudflare Workers Builds builds the `uat` branch to `lotdaze.recd-it.app`.
4. **Promote to production** (once it exists): PR `uat → main`, then tag: `git tag v0.x.0 && git push --tags`.

Never commit straight to `uat` or `main`, and never merge `uat` into `main` just to make a build work.

## Things to know

- **Migrations are forward-only.** Once a migration has run on UAT or prod it's never changed in
  meaning. Fix problems with a new migration. (Formatting-only restyles are the one exception, proven
  with `supabase/tests/sql_equivalence.py`; see docs/sql-style.md.)
- **App vs schema timing:** Cloudflare and the GitHub deploy start at the same time, so the new app can
  be live a minute or two before its migrations. Ship a migration before (or with) the screen that
  needs it.
- **Preview builds** (every non-`uat` branch, including `develop`) get a `*.workers.dev` URL. They use
  the same build variables, so they talk to the **UAT database**. A preview of a feature whose
  migration hasn't reached UAT yet will error on that screen; that's expected.
- **Hotfix on UAT:** branch from `uat`, PR into `uat`, then merge `uat` back into `develop` so the two
  don't drift.

## One-time setup (Lucas, in the GitHub and Cloudflare dashboards)

1. **GitHub → Settings → General → Default branch:** `develop`.
2. **GitHub → Settings → Secrets and variables → Actions → Variables:** add `UAT_SUPABASE_PROJECT_ID`
   = `patqhjoxxicpmohrepfu`, then delete the old `SUPABASE_PROJECT_ID`. The secrets
   (`SUPABASE_ACCESS_TOKEN`, `SUPABASE_DB_PASSWORD`) stay as they are: repository secrets are shared
   with every environment. The `uat` environment is created automatically on the first deploy.
3. **Cloudflare → Workers & Pages → `lotdaze` → Settings → Build → Branch control:** production branch
   `uat` (keep "builds for non-production branches" on, for previews).
4. *(Optional)* **GitHub → Settings → Branches:** protect `uat` and `main` (require a PR and the
   **Database** + **Web app** checks).

## Later: a production environment

When LotDaze gets real users beyond the alpha:
1. A new Supabase project for prod. The free plan allows two active projects (Rec'd It UAT + LotDaze
   UAT use both today), so this means the Pro plan or pausing a project.
2. GitHub: variable `PROD_SUPABASE_PROJECT_ID` (+ `PROD_SUPABASE_POOLER_HOST` if its pooler host
   differs), and the prod project's `SUPABASE_DB_PASSWORD` as a secret of the **production**
   environment (it overrides the repository secret there).
3. Cloudflare: a second Worker building `main`, with the prod project's build variables and the prod
   domain. Supabase Auth URLs + Resend SMTP on the prod project, same as UAT (README).
4. Grant staff on prod by hand (README "Granting staff").
