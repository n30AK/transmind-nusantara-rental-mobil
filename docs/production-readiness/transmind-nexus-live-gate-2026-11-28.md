# TransMind Nexus — Production Live Gate Audit

**Audit date:** 2026-11-28  
**Repository:** `n30AK/transmind-nusantara-rental-mobil`  
**Baseline:** `main` at the post-PR #111 deployment baseline (`51fe7ad`)  
**Scope:** Read-only inspection of the repository and connected Supabase projects. No production data, schema, keys, Edge Functions, or website deployments were changed during this audit.

## Executive decision

**Do not switch the trial page from simulation to live lead capture yet. Do not redeploy the production Edge Function yet.**

The production Supabase project is healthy and already contains the `transmind-ai` Edge Function (ACTIVE, version 12), and the inspected CRM/AI tables and two required RPCs exist. However, the live path is not production-ready from a security/privacy perspective. The latest website trial page intentionally presents a simulation and warns that AI integration, lead storage, and follow-up are not connected.

This is a gated release, not a rebuild. Keep the current public simulation and booking path stable while closing the items below in isolated PRs and a non-production test environment.

## Systems identified

| Component | Observed state |
|---|---|
| GitHub Pages deployment | Latest reported workflow succeeded |
| SEO + AI QA workflows | Latest reported workflows succeeded |
| Production Supabase | `ynigwuutmqpnfnkhlaip`, ACTIVE_HEALTHY |
| Development Supabase | `unbysxbtzuncifugiqql`, ACTIVE_HEALTHY |
| Production `transmind-ai` | ACTIVE, version 12, `verify_jwt=false` |
| Development `transmind-ai` | Function not found |
| Required CRM/AI tables inspected | 12 of 12 present in production |
| Required RPCs inspected | 2 of 2 present in production |
| Trial page | Simulation; no live lead persistence |

The existence of a deployed function and database objects does not prove end-to-end functionality. The inspected 24-hour function log query returned no matching `transmind-ai` request records; this is not proof that the endpoint is unreachable, only that no matching recent invocation was observed in that query window.

## Release-blocking findings

### P0 — Public Edge Function has no JWT verification

Production `transmind-ai` is deployed with `verify_jwt=false`. The function checks the HTTP Origin against the public website, but Origin is not caller authentication and can be forged by non-browser clients. A public endpoint that writes to CRM tables must have abuse controls and a trusted request boundary.

**Required remediation:** put the browser behind a server-side gateway (preferably the existing site edge/Cloudflare layer) that enforces request size, rate limits, abuse controls, and a server-held credential; validate that credential server-side in the Edge Function. Do not put a shared secret in browser JavaScript. Keep JWT verification enabled where compatible with the public flow, or implement and verify an explicit server-to-server authentication design before deployment. Do not simply toggle `verify_jwt=true` without verifying the browser's current Supabase auth headers and the gateway flow.

### P0 — Stored customer memory can be read without explicit consent

In the current `transmind-ai` source, prior customer memory is queried using a supplied phone number or name before checking that the current request carries explicit consent. The resulting memory can influence the assistant response. This creates a privacy and account-enumeration risk: knowledge associated with a customer identity must not be disclosed merely because a visitor supplies a name or phone number.

**Required remediation:** do not read or personalize from stored customer memory until identity is verified through an appropriate mechanism and consent/purpose is recorded. A raw name/phone match is not identity verification. Separate anonymous session context from customer profile memory.

### P0 — Anonymous-executable SECURITY DEFINER RPCs need function-by-function authorization review

The Supabase security advisor reported 21 public-schema SECURITY DEFINER functions executable by `anon`. A direct catalog check confirmed anonymous execution on these sensitive examples:

- `nexus_customer_care_dashboard(p_days)`
- `partner_booking_action(p_booking_id, p_action, p_note)`
- `partner_booking_queue()`
- `get_or_create_customer(p_name, p_phone)`
- `create_booking(...)` and both inspected overloads of `create_booking_with_attribution(...)`
- `submit_customer_verification(...)`
- `get_booking_for_verification(...)` and `get_booking_by_verification_token(...)`

Some public RPCs may be intentionally exposed and may contain internal guards. The grant alone does not prove exploitability. However, every SECURITY DEFINER body must be inspected for caller authorization, input validation, booking-token entropy/expiry, data minimization, and safe search paths. In particular, dashboard and partner action/queue RPCs must not return or mutate operational data for anonymous callers.

**Required remediation:** revoke `EXECUTE` from `anon` for administrative/internal functions; retain only explicitly designed public RPCs after reviewing their function bodies and tests. Do not apply a blanket revoke without preserving the public booking and availability journey.

### P1 — RLS is enabled but several AI/customer tables have no policies

The production catalog check found RLS enabled with zero policies on:

- `ai_companion_messages`
- `ai_companion_sessions`
- `customer_care_memory`

The security advisor also reported other RLS-enabled/no-policy tables. Zero policies is usually a deny-by-default posture for client roles, but the application currently writes through a service-role Edge Function. This is not a reason to open policies. Confirm that browser roles cannot read or write these tables and that the server-side function is the only intended write path.

**Required remediation:** keep RLS enabled; document service-role-only access; add narrowly scoped policies only if a legitimate authenticated client use case exists. Verify role grants and API exposure for each table.

### P1 — Lead/follow-up writes need idempotency and consent consistency

The Edge Function creates/updates a lead and queues multiple follow-up stages. The current code also inserts a CRM task and communication queue records on each qualifying request. Repeated messages or retries can create duplicate tasks/communications unless an idempotency contract is enforced. Memory items marked as consent-revoked also have a path that writes an interaction record, which needs a privacy review.

**Required remediation:** introduce a stable request/event idempotency key, deduplicate CRM tasks and communication events, honor consent revocation across every storage path, and ensure queued follow-ups are cancelled when consent is withdrawn or a booking is completed.

### P1 — AI capability must be described honestly

The inspected `transmind-ai` function currently uses a rule-based intent classifier and templated response builder. It performs useful operational classification and quote lookup, but this is not evidence of a connected generative AI model. The trial page should not claim generative AI is live until an approved provider/model, server-side secret, error handling, budget limits, and monitoring are configured and tested.

## Safe release plan

1. **Preserve the public baseline.** Keep the current simulation and live booking route unchanged while working.
2. **Create an isolated non-production test path.** The development Supabase project currently has no `transmind-ai` function. Provision only the required schema/functions there through reviewed migrations; never copy real customer PII into development.
3. **Harden the request boundary.** Implement a server-side gateway and rate limiting; add bounded payloads, request validation, abuse monitoring, and a tested server-to-server credential.
4. **Fix privacy before personalization.** Remove name/phone-only memory retrieval. Require verified identity and recorded consent before accessing customer memory. Add a consent withdrawal path.
5. **Harden database authorization.** Review each SECURITY DEFINER body and grant. Keep public booking RPCs functional while removing anonymous access from internal/admin functions.
6. **Make writes idempotent.** Add deduplication for lead events, CRM tasks, follow-up queue stages, and communications; test retry behavior and consent revocation.
7. **Connect the trial page through the gateway.** Only after the above passes, replace the simulation path in a separate PR. Keep the simulation fallback when the backend is unavailable.
8. **Run acceptance tests with synthetic records.** Verify quote accuracy against active master data, lead capture after explicit consent, Customer Care visibility, follow-up scheduling/cancellation, admin handoff, booking conversion, and no duplicate records.
9. **Deploy in a controlled release.** Review the PR, confirm owner authorization for production changes, deploy during an agreed window, run smoke tests, and keep a rollback commit ready.

## Required acceptance criteria

- Anonymous callers cannot read customer memory, CRM dashboards, partner queues, or invoke privileged actions.
- Public booking and availability still work as intended.
- AI endpoint rejects forged-origin-only requests and enforces server-side rate limits.
- No real customer memory is returned based only on a name or phone number.
- Lead data is stored only after clear consent; withdrawal stops future follow-ups and suppresses personalization.
- Retried requests do not create duplicate leads, tasks, or communication events.
- Quotes use current active price master data and clearly label any exclusions.
- Booking confirmation is based on the authoritative booking record, not a client-supplied success flag.
- Trial UI clearly distinguishes rule-based assistance from a generative model, if one is later enabled.
- Production smoke tests pass and monitoring confirms successful requests without elevated error/abuse rates.

## Production safety boundary

This audit intentionally did **not**:
- alter production database schema or records;
- change any production grants or RLS policies;
- deploy or replace `transmind-ai`;
- change Supabase keys or secrets;
- modify the live website or merge a deployment PR.

Production changes remain gated because the findings affect booking, customer identity, customer data, and CRM operations. The correct next move is to implement and verify the security/privacy fixes in development, then request explicit owner approval for the production release.
