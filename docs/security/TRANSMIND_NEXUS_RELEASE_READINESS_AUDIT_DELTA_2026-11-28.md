# TRANSMIND NEXUS — Release Readiness Audit Delta

Date: 2026-11-28 (Asia/Jakarta)

Status: **READ-ONLY AUDIT — RELEASE BLOCKED**

This document records a follow-up verification against the connected Supabase projects and GitHub PR #114. It adds current findings to the earlier technical review. It does not authorize or perform production changes.

## 1. Environment boundary

| Environment | Project | Result |
|---|---|---|
| Production | `ynigwuutmqpnfnkhlaip` | Metadata and advisors inspected read-only; no changes |
| Existing Development | `unbysxbtzuncifugiqql` | Inspected read-only; not accepted as isolated pilot staging |
| Dedicated staging | Not provisioned | No new project/branch created; no cost incurred |

The Development project currently has no Supabase development branches. The prior proposed branch was not created because the user declined the estimated recurring branch cost. Do not create a chargeable branch/project without explicit cost approval.

## 2. Current Production advisor snapshot

Follow-up Security Advisor results on 2026-11-28:

| Finding | Count | Treatment |
|---|---:|---|
| RLS enabled without policies | 29 | Review each table's intended deny-by-default behavior and grants |
| SECURITY DEFINER functions executable by anon | 21 | Review each function and intended public access individually |
| SECURITY DEFINER functions executable by authenticated | 81 | Review per-function authorization and data scope |
| Extension in public schema | 1 | Review migration implications; do not move blindly |
| Leaked-password protection disabled | 1 | Enable only through an approved Auth configuration change |

Production Health Advisor returned no lints in this snapshot. This does not cancel the security blockers above or prove application health end-to-end.

## 3. P0: Production AI endpoint trust boundary

The deployed `transmind-ai` Edge Function is ACTIVE, version 12, with `verify_jwt=false`.

Read-only source inspection confirmed:
- The handler checks a fixed website Origin but does not validate a caller JWT or authenticated user identity.
- It creates a Supabase client using the server-side service-role key.
- It accepts a caller-supplied `session_id`, message, and optional lead details.
- When lead details are supplied, it can create/update CRM and customer-care records.
- It queries customer interaction memory using caller-supplied phone number or name.

Origin/CORS validation is not authentication. A non-browser client can forge an Origin header. This endpoint therefore remains a **P0 release blocker** for external pilot and commercial onboarding.

Required remediation in an isolated staging environment:
1. Introduce a server-side identity/trust model for every privileged operation.
2. Bind conversation/session identifiers to an authenticated or securely issued server-side session; do not trust caller-supplied identifiers alone.
3. Never authorize customer-memory reads using only a caller-supplied phone number or name.
4. Enforce consent, customer ownership, tenant scope, retention and deletion rules.
5. Add abuse/rate limits, payload validation, logging without secrets, and negative tests.
6. Verify the service-role key is never delivered to browser code.
7. Compare the staged implementation and deployed release artifact before any production rollout.

Do not conduct penetration tests or change this endpoint in Production as part of this audit.

## 4. P0: Development project is not pilot-ready

Current Development Security Advisor snapshot:

| Finding | Count | Treatment |
|---|---:|---|
| RLS enabled without policies | 6 | Confirm intended closed access |
| Views using SECURITY DEFINER | 26 | Review exposure, grants, tenant predicates and view ownership |
| SECURITY DEFINER functions executable by anon | 3 | Review each public RPC and its business requirement |
| SECURITY DEFINER functions executable by authenticated | 18 | Review each function's caller checks and data scope |
| Leaked-password protection disabled | 1 | Address before privileged-user pilot |

The Development `nexus-partner-driver-intake` function is ACTIVE with `verify_jwt=false`. Its custom authorization and provisioning paths must be tested against the exact intended actor matrix before any partner or device integration is enabled. CORS wildcard configuration is not an authorization control.

## 5. P0: Accounting authorization gaps verified from live Development catalog

The following policy definitions were inspected read-only:

- `ap_bills` and `ar_invoices`: write-policy `WITH CHECK` validates organization scope but does not repeat the `accounting.manage` permission requirement.
- `ap_bill_lines` and `ar_invoice_lines`: write-policy `WITH CHECK` validates parent bill/invoice organization but does not repeat the `accounting.manage` permission requirement.
- `tax_profiles` and `tax_payments`: write-policy `WITH CHECK` validates organization scope but does not repeat the `tax.manage` permission requirement.
- `accounting_periods`: write-policy `WITH CHECK` validates organization scope but does not repeat the `accounting.close` permission requirement.

These are authorization-policy gaps requiring correction in staging and negative tests for unauthorized INSERT/UPDATE, not blanket policy replacement.

Journal-entry and journal-line write policies include accounting-manage permission checks. However, posted-entry immutability, reversal-only correction, balanced posting, period-state enforcement, account ownership and idempotency still require explicit database-level validation. Do not infer that these controls are complete from the presence of the ledger tables.

## 6. CI and repository evidence

PR #114 remains open, unmerged and Draft. Its head commit is `c8287dbb97d447126ac5f506acf0e4d7edf122ec`.

The GitHub connector returned no PR-triggered workflow runs and no combined commit statuses for that head SHA at audit time. This is **absence of CI evidence**, not a passing test result.

The existing PR remains documentation-only. It must not be described as a completed staging implementation.

## 7. Release gates — still blocked

Before a controlled external pilot:
1. Dedicated staging must be isolated from Production, with synthetic data only.
2. P0 AI endpoint and partner-intake trust boundaries must be fixed and tested in staging.
3. All exposed tables, views and SECURITY DEFINER functions must have documented grants, caller checks and tenant scope.
4. Accounting authorization, posting, immutability and reversal tests must pass.
5. Cross-tenant negative tests must prove isolation for owner, staff, partner, driver, viewer and anonymous actors.
6. Secret/dependency scans, backup/restore, session revocation, MFA for privileged users, audit logging and rate-limit tests must pass.
7. GPS consent, assignment validation, stale/replay rejection and location access must pass.
8. Product owner and system owner must approve the exact release candidate and pilot scope.

Production remains read-only until its separate release authorization is recorded. No external accounts are to be issued before the gates above pass.

## 8. Work deliberately not performed

- No Production database, policy, function, key, data, Auth setting or deployment was changed.
- No Development schema, data, function or policy was changed.
- No new Supabase project, branch, compute or paid resource was created.
- No external pilot account was created.
- No production penetration test was run.

**Release decision: BLOCKED.** The next implementation target is an isolated, cost-approved staging environment and a staged remediation/test package, beginning with the AI trust boundary and accounting authorization controls.


## 9. Application surface and pilot UX readiness

Read-only inspection of the current `main` application source found:

- The NEXUS app shell exposes tenant/operational administration sections such as User, Role & Permission, Organization, Branch, System Setting, Pricing Setting, Integration, API and Audit Log.
- The inspected NEXUS navigation and admin application source did not expose a distinct platform-wide Super Admin workspace for global tenant lifecycle, license lifecycle, subscription/trial enforcement, platform-wide module entitlements or global system health. Existing tenant administration must not be represented as completed platform Super Admin functionality.
- The NEXUS frontend configuration points to the Production Supabase URL and uses a browser publishable key. A publishable key is expected to be browser-visible; it is not a service-role secret. The production URL binding means this live app shell must not be used for synthetic write tests.
- The “Coba NEXUS 7 Hari — Tanpa Login” page inspected is a separate local demo surface using browser local storage; no Supabase client or API fetch was found in that page. It is not evidence of a provisioned, tenant-isolated SaaS trial with server-enforced expiry, license entitlements or auditable onboarding.

These are findings about the inspected app shell and trial page, not a claim that no related backend code exists anywhere in the repository. The global platform control center and commercial trial/license lifecycle remain unverified/incomplete.

## 10. Existing QA workflow gap

The current `.github/workflows/staging-qa.yml` is bound only to the legacy branch `staging/transmind-ui-next-20260923`. It checks a small set of static HTML markers and a production-deploy guard. It does not run backend authorization, RLS, cross-tenant, accounting, Edge Function, GPS, backup/restore or subscription lifecycle tests.

The Production deployment workflow runs on pushes to `main`. The audit PR branch is not a Production deployment and had no PR-triggered workflow runs or commit statuses at verification time. A dedicated, non-production integration-test pipeline is required before pilot acceptance.
