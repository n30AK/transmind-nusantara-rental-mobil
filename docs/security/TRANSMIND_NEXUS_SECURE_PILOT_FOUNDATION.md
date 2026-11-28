# TRANSMIND NEXUS — Secure Pilot Foundation

Status: **AUDIT / DESIGN ONLY — NOT APPROVED FOR EXTERNAL PILOT**

Date: 2026-11-28 (Asia/Jakarta)

## 1. Authorization boundary

This work is authorized to prepare a controlled pilot and staging environment. It does **not** authorize changes to the production Supabase project, production data, production keys, production Edge Functions, production policies, or production deployment.

Production Supabase project: `ynigwuutmqpnfnkhlaip` — read-only inspection only.

Existing development Supabase project: `unbysxbtzuncifugiqql` — inspection only until a separate staging strategy is approved and isolation is verified.

No external TransMind or partner accounts may be created until every acceptance gate in this document is passed and signed off.

## 2. Repository posture

Repository: `n30AK/transmind-nusantara-rental-mobil`

A repository metadata check on 2026-11-28 reported visibility `private`. Keep repository access limited to authorized maintainers. This does not by itself protect deployed frontend assets: browser-delivered JavaScript and static assets remain inspectable by visitors.

Before pilot:
- Review collaborator and deploy-token access.
- Scan current files and Git history for secrets; rotate any credential that may have been committed.
- Keep server-side secrets out of frontend bundles and public build artifacts.
- Preserve a tagged, hashed baseline of the release candidate.

## 3. Production read-only security snapshot

Supabase Security Advisor was queried read-only for production project `ynigwuutmqpnfnkhlaip`. Snapshot observed at approximately `2026-11-28T05:55:28Z`.

| Advisor finding | Count | Required treatment |
|---|---:|---|
| RLS enabled without policies | 29 | Review each table's intended access model; closed-by-default may be intentional, but must be documented |
| SECURITY DEFINER functions executable by anon | 21 | Review function body, grants, schema exposure, caller identity checks, and business need; revoke or redesign where not explicitly public |
| Extension installed in public schema | 1 | Assess compatibility and move only through a separately approved migration |

These are advisory findings, not proof that every item is exploitable. No production change is authorized by this report.

## 4. Required staging architecture

Create a separately isolated Supabase staging project and staging deployment. Do not use production credentials. Do not copy production personal data. Seed synthetic organizations, partners, users, vehicles, bookings, and GPS events only.

Required boundaries:
- Separate project/database, API URL, keys, auth users, storage buckets, and environment variables.
- No service-role key in browser code.
- No shared production secrets or webhook signing keys.
- Staging domains and callback URLs must be explicit allowlists.
- No production data replication unless a separately approved, minimized, anonymized process exists.
- Backups and a tested restore procedure before pilot.

The existing development project is not automatically considered staging. Its suitability must be reviewed before reuse.

## 5. Security requirements

### Identity and access
- Enforce verified JWT authentication on private endpoints.
- Use server-controlled role/organization membership; never authorize using user-editable metadata.
- Apply least-privilege RBAC and tenant-scoped authorization on the server.
- Require MFA for owner and privileged operator accounts.
- Short-lived sessions for privileged access; revoke sessions on account disablement.
- Invite-only account creation; no public role selection.

### Database and RPC
- Review RLS on every exposed table and view.
- Review views for RLS bypass behavior; use security-invoker semantics where appropriate.
- Inventory every SECURITY DEFINER function, its owner, search_path, grants, and caller checks.
- Revoke default PUBLIC/anon execution unless the endpoint is intentionally public and safely constrained.
- Ensure tenant predicates are enforced in database policies or trusted server-side code, not only in the UI.

### API and application
- Validate inputs and enforce rate limits on authentication, booking, AI, and device endpoints.
- Apply CSRF/CORS protections appropriate to the auth model; Origin checks are not authentication.
- Prevent IDOR/BOLA by checking organization and resource ownership for every request.
- Add audit events for sign-in, role changes, exports, sensitive reads, and administrative mutations.
- Run dependency, secret, and static-analysis scans in CI.

### Data protection
- Use synthetic data during initial pilot.
- Limit export and bulk download.
- Define retention, deletion, and incident-response procedures.
- Obtain documented consent and provide notice for location tracking.

## 6. Hybrid GPS rollout

Phase A — smartphone:
- Use an authenticated driver/partner application session.
- Collect location only during an explicitly active trip or approved work window.
- Record device identity, timestamp, accuracy, and consent state.
- Validate trip-to-driver-to-vehicle assignment server-side.
- Detect stale, impossible, duplicated, and anomalous location events.

Phase B — dedicated vehicle tracker:
- Give each device a unique credential; store only credential hashes where feasible.
- Authenticate device messages and reject replayed or stale payloads.
- Bind device to a vehicle and tenant through an owner-controlled workflow.
- Scope map/history access by tenant and role.

Do not expose live vehicle locations to pilot evaluators unless the tenant, vehicle, and user authorization checks have passed.

## 7. Pilot acceptance gates

External pilot remains blocked until all gates pass:

1. Repository and deployment secret scan completed; exposed credentials rotated.
2. Production remains unchanged; staging credentials and endpoints are demonstrably separate.
3. All exposed tables/views have reviewed RLS and grants.
4. All SECURITY DEFINER functions have reviewed grants, search_path, ownership, and authorization checks.
5. JWT verification and role/tenant authorization pass negative tests.
6. Cross-tenant access tests return no unauthorized data.
7. Rate limiting, session expiry, MFA for privileged users, and account revocation are tested.
8. Audit logs capture required security events without storing secrets.
9. Synthetic-data seed and backup/restore are tested.
10. GPS consent, device authentication, assignment validation, and location access controls pass.
11. Pilot terms, privacy notice, test scope, and incident contacts are approved.
12. Product owner signs the release checklist.

## 8. Negative test matrix

At minimum, test:
- Anonymous request to every private endpoint.
- Expired, malformed, and wrong-audience JWT.
- User A attempting to read or mutate tenant B records.
- Partner attempting owner/admin actions.
- Viewer attempting write/export operations.
- Changed resource IDs and organization IDs in request bodies.
- Repeated login, OTP, booking, and AI requests.
- Replayed GPS payload and device credential from a different vehicle.
- Disabled account using an existing session.
- Export and storage URL access after access revocation.

All tests must run against staging, never as an attack against production.

## 9. GPS and pilot scope

Initial pilot preference: smartphone-first hybrid GPS, then dedicated vehicle devices.

Recommended initial cohort: 2–5 partner organizations, subject to written approval and readiness. Start with synthetic data and controlled demonstrations; move to real operational data only after consent, privacy, and access controls are approved.

## 10. Non-goals of this change

This foundation document does not:
- Modify production database, policies, keys, functions, data, or deployment.
- Create external user accounts.
- Grant source-code or infrastructure access to TransMind.
- Declare the application secure or production-ready.
- Authorize penetration testing outside a written scope.
- Transfer intellectual property or grant a software license.

## 11. Evidence and follow-up

Attach to the audit record:
- Timestamped Supabase Advisor exports for production and staging.
- Repository visibility and collaborator review.
- Secret-scan and dependency-scan results (redacted).
- RLS/policy/grant/function inventory.
- Test evidence and release-gate sign-off.

**Release decision: BLOCKED** until all acceptance gates are evidenced and approved.
