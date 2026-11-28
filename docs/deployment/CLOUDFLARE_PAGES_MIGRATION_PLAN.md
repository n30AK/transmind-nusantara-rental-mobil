# TRANSMIND NEXUS — Cloudflare Hosting Migration Plan

**Status:** PREPARATION ONLY — no hosting, DNS, production, or backend changes have been made.  
**Repository:** `n30AK/transmind-nusantara-rental-mobil` (private)  
**Baseline:** `main` at the time this plan was prepared.

## 1. Current-state findings

- The repository is private and its GitHub metadata reports `has_pages: false`.
- `.github/workflows/deploy.yml` is still named for GitHub Pages and calls `actions/configure-pages`, `upload-pages-artifact`, and `deploy-pages`. The observed 404 at the Configure Pages step is consistent with Pages not being enabled/configured for this repository.
- The repository homepage metadata still points to the Vercel app URL. This means the actual live hosting path must be confirmed in the Cloudflare/Vercel dashboards before changing any deployment workflow.
- The current public SEO QA workflow checks the production custom domain directly. Its live endpoint checks are not preview-safe and should not be used as a pull-request preview gate.
- The site is currently a static HTML/JavaScript repository at its root. The existing Pages workflow uploads the repository root; the Cloudflare build configuration must be confirmed against the actual generated/public files before first deployment.

## 2. Target architecture

1. **Cloudflare Pages** — static public website and preview deployments, connected directly to this private GitHub repository.
2. **Supabase** — remains the existing database, Auth, Storage, and Edge Functions backend. Hosting migration does not imply a Supabase migration.
3. **Cloudflare Workers** — introduce only when a specific server-side route or edge workload is identified and reviewed. Do not mechanically port Supabase Edge Functions to Workers.
4. **GitHub Actions** — retain repository-local CI, syntax checks, unit tests, static SEO checks, and controlled live smoke tests. Do not use GitHub Pages deployment actions for the Cloudflare Pages Git integration path.

## 3. Cloudflare Pages setup (manual account authorization required)

In Cloudflare Dashboard:

1. Open **Workers & Pages → Create application → Pages → Connect to Git**.
2. Authorize the **Cloudflare Workers and Pages** GitHub App for the owning GitHub account and grant access only to `n30AK/transmind-nusantara-rental-mobil`.
3. Select branch `main`.
4. Start with **no build command** for this plain static HTML site. Set the build output directory to the repository root (Cloudflare Pages UI value `.`), then verify the preview contains `index.html`, `robots.txt`, `sitemap.xml`, and the public HTML pages. If a build step is later discovered, update this configuration in a separate reviewed change.
5. Keep production branch deployments and non-production preview deployments distinct. Enable PR/branch previews for acceptance testing.
6. Do not add production secrets to the repository. Configure only required environment variables in Cloudflare settings, with separate Preview and Production scopes.

**Important:** choose Git integration intentionally. Cloudflare Pages documents that a Git-integrated project cannot later be converted to Direct Upload. Do not create duplicate Pages projects or attach the production domain until the first preview is verified.

## 4. Repository workflow changes — after a preview URL exists

- Retire the GitHub Pages deploy job only after the Cloudflare Pages Git integration is confirmed and a successful preview exists.
- Keep local/static checks on pull requests.
- Split live checks into a separately controlled job with an explicit target URL:
  - Pull requests: use the Cloudflare preview URL supplied by the deployment integration; do not hit the production domain.
  - Main/release: use the verified Cloudflare production URL only after cutover approval.
  - Scheduled monitoring: use the currently authorized production URL and report outages without making deployments.
- Never infer preview URLs from branch names. Capture the actual Cloudflare deployment URL from its deployment status/check.
- Keep IndexNow submission and Lighthouse production checks behind successful production deployment and a release gate. Do not submit preview URLs to IndexNow.

## 5. Acceptance gates before production cutover

- [ ] Cloudflare preview deployment succeeds from the private repository without exposing source code.
- [ ] Preview serves the homepage and all sitemap-declared public pages with HTTP 200.
- [ ] `robots.txt`, `sitemap.xml`, canonical URLs, metadata, JSON-LD, and internal links are correct for the preview/production hostname strategy.
- [ ] Browser console has no blocking errors; booking/contact forms and required client-side integrations work.
- [ ] Authentication and Supabase calls work with the intended production-safe origin/CORS configuration; no backend policy or secret is weakened to make the preview pass.
- [ ] Security headers, redirects, caching, 404 behavior, and asset paths are verified.
- [ ] Lighthouse and mobile smoke checks meet the agreed thresholds.
- [ ] Production custom-domain mapping and DNS plan are reviewed by the owner.
- [ ] Rollback route to the existing hosting provider is documented and tested.

## 6. Explicit no-touch boundaries

Until the owner approves the cutover:

- Do not change DNS, nameservers, registrar settings, or production custom-domain routing.
- Do not remove or disable the current Vercel deployment/project.
- Do not disable the existing GitHub Pages workflow until Cloudflare preview is proven.
- Do not change Supabase Production schema, data, Auth settings, keys, Edge Functions, policies, or deployment.
- Do not create paid resources or enable paid Cloudflare features without explicit cost approval.
- Do not place service-role keys, API tokens, or other secrets in Git, workflow YAML, browser code, or build logs.

## 7. Known blockers / required external action

A connected Cloudflare account/API is not available to this workspace. A repository-only change cannot authorize the Cloudflare GitHub App, create the Pages project, inspect account billing, or validate the generated preview URL. The repository owner must complete the Git authorization and initial Pages project setup in Cloudflare. After the preview URL exists, the workflow can be safely adapted to consume that real URL.

## 8. Rollback

Before cutover, rollback is simply to leave the current hosting and DNS untouched and disconnect/delete only the unused preview project if desired. After an approved cutover, rollback requires restoring the previous DNS/hosting target using the documented prior values; keep the old provider deployment available until the Cloudflare production domain passes the full acceptance suite.

---

**Decision:** Cloudflare Pages is the preferred static-site target; Supabase remains the backend; Workers are conditional, not a default migration target. This document is a plan, not evidence of a deployed or production-ready Cloudflare site.
