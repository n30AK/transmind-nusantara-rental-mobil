# TRANSMIND NEXUS — Technical Security Review (Read-only)

Date: 2026-11-28 (Asia/Jakarta)

Scope: read-only inspection of Supabase project metadata, Security Advisor results, deployed Edge Function metadata/source, and the current GitHub default-branch source. No production resources were changed.

## 1. Production project: `ynigwuutmqpnfnkhlaip`

### Security Advisor snapshot

Observed at approximately `2026-11-28T05:55:28Z`:

| Finding | Count | Interpretation |
|---|---:|---|
| RLS enabled without policies | 29 | Review intended closed-table design, table grants, and all access paths |
| Public/anon can execute SECURITY DEFINER functions | 21 | Review each function's purpose, body, search_path, grants, and authorization |
| Extension in public schema | 1 | Review whether `vector` can be relocated safely |

Do not bulk-add policies or bulk-revoke function grants. Both can break intended workflows. Each table and function requires an access-design review.

### Deployed Edge Function metadata

| Function | Status | Version | verify_jwt |
|---|---|---:|---|
| `transmind-ai` | ACTIVE | 12 | false |
| `nexus-autonomous-runtime` | ACTIVE | 16 | false |
| `upload-customer-document` | ACTIVE | 4 | true |
| `clever-handler` | ACTIVE | 10 | false |

### Critical code-level observation: `transmind-ai`

The deployed function source was retrieved read-only. Its request handler:
- Checks the request Origin against the website domain, but does not validate a caller JWT or authenticated user identity in the handler.
- Creates a Supabase client using `SUPABASE_SERVICE_ROLE_KEY`.
- Accepts client-supplied session and lead details, then writes AI sessions/messages and can create or update customer-care/CRM records when consent fields are supplied.
- Looks up prior customer-interaction memory using a phone number or customer name supplied in the request.

**Risk:** Origin/CORS is not authentication. Non-browser clients can forge an Origin header. A public unauthenticated endpoint using a service-role client creates an abuse and privacy boundary that must be redesigned before external pilot. Do not assume CORS prevents direct API calls.

**Required fix in staging first:** move privileged operations behind a server-side trust boundary; authenticate users or use a tightly constrained anonymous challenge/session design; never let caller-supplied phone/name alone authorize customer-memory lookup; add rate limits/abuse controls; minimize stored data; enforce consent and retention; test negative and cross-customer cases. Keep service-role credentials server-only.

### `nexus-autonomous-runtime`

The deployed function also has `verify_jwt=false`, but its source includes a custom `x-nexus-runtime-secret` check and compares a SHA-256 digest against a stored configuration value. It also accepts a legacy environment-secret fallback.

This is a separate custom-auth design and is not equivalent to the unauthenticated AI endpoint. Review the legacy fallback, secret rotation, timing-safe comparison, and trigger permissions in staging. Do not change production during this review.

### Source/deployment consistency

The deployed `transmind-ai` source differs from the current GitHub `main` version in the inspected sections (the repository version contains additional complaint-triage and customer-recovery logic not present in the retrieved deployed version). Treat this as deployment drift until a complete source diff and release provenance check is performed.

## 2. Development project: `unbysxbtzuncifugiqql`

Security Advisor snapshot:

| Finding | Count | Level |
|---|---:|---|
| RLS enabled without policies | 6 | INFO |
| Views using SECURITY DEFINER | 26 | ERROR |
| Public/anon executable SECURITY DEFINER functions | 3 | WARN |
| Authenticated executable SECURITY DEFINER functions | 18 | WARN |
| Leaked password protection disabled | 1 | WARN |

The existing development project is **not accepted as a pilot environment** until these findings are reviewed and resolved or explicitly justified. In particular, SECURITY DEFINER views and administrative RPCs require a full access-control review.

Development Edge Function metadata showed `nexus-partner-driver-intake` with `verify_jwt=false`; its custom authentication, signature, and abuse-control implementation must be reviewed before any partner/device integration is enabled. Other listed development functions reported `verify_jwt=true`.

## 3. Repository and deployment observations

- GitHub repository metadata currently reports visibility `private`.
- The static website deployment workflow deploys from `main`; this PR branch does not trigger the production deployment workflow.
- A staging QA workflow exists but is bound to an older branch name and performs only basic static-page checks. It is not a substitute for backend security tests.
- Frontend publishable/anon keys are expected to be visible in browser code; they are not service-role secrets. Security must be enforced by RLS, grants, and trusted server-side authorization.
- Static frontend assets delivered to a browser remain inspectable even when the Git repository is private. Repository privacy protects source history and collaboration access, not browser-delivered assets.

## 4. Priority order

1. **P0 — staging blocker:** redesign and test `transmind-ai` trust boundary; no production change.
2. **P0 — staging blocker:** inspect and constrain public SECURITY DEFINER functions and views; do not bulk-revoke without workflow analysis.
3. **P0 — staging blocker:** validate tenant isolation, role escalation resistance, and customer-memory access.
4. **P1:** reconcile deployed Edge Function source with GitHub release source and document provenance.
5. **P1:** review `nexus-autonomous-runtime` custom secret lifecycle and legacy fallback.
6. **P1:** inspect `nexus-partner-driver-intake` authentication before GPS/device integration.
7. **P2:** upgrade staging QA to include automated auth, RLS, IDOR/BOLA, rate-limit, secret-scan, and dependency checks.

## 5. Explicit safety status

- Production Supabase: **READ-ONLY — unchanged by this review**.
- Production deployment: **unchanged**.
- External TransMind accounts: **not created**.
- Existing development project: **not approved as pilot staging**.
- New isolated staging project: **not yet provisioned**.
- External pilot: **BLOCKED pending all acceptance gates**.

This review is a technical inspection, not a penetration test or a claim that the application is secure.
