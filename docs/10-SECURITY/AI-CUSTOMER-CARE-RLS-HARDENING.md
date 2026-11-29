# Customer-care RLS hardening — review notes

## Scope
Production catalog inspection on 2026-11-29 confirmed broad
`USING (true)` / `WITH CHECK (true)` policies on:
- `customer_care_leads`
- `customer_care_followup_queue`
- `customer_care_learning`

`customer_care_memory` has RLS enabled but currently has no policy, so it is
already inaccessible through ordinary authenticated/anon table access. The
migration creates an explicit admin-only policy there while replacing the
three broad policies above.

Authenticated access is narrowed to users for whom
`public.has_permission('admin.manage')` returns true. The production
`public.has_permission(text)` function exists and delegates to
`nexus_private.has_permission(text)`. Anonymous table grants are revoked.
The scheduler RPC is revoked from PUBLIC, anon, and authenticated and granted
to service_role. The active pg_cron job runs every five minutes as
`postgres`; catalog privilege inspection confirms postgres retains execute
permission, so the scheduler's role remains able to invoke it.

## Important limitation — tenant isolation is not complete
The inspected table definitions do not include a `tenant_id` column or a
verified tenant-membership predicate. An administrator with `admin.manage`
may therefore still have visibility beyond a single tenant, depending on how
that permission is assigned. This migration is a containment measure only.
Do not approve production rollout or pilot customer data on the strength of
this change alone.

## Required verification before merge / rollout
1. The connected `TRANSMIND-DEVELOPMENT` project does not currently contain
   these customer-care tables, and the production project has no Supabase
   development branches. Provision a schema-faithful isolated staging copy
   before applying the migration; do not use production for the test.
2. Verify a signed-in user without `admin.manage` receives zero rows and
   cannot insert, update, or delete in all four tables.
3. Verify a signed-in administrator can perform the intended customer-care
   workflow.
4. Verify anon cannot access the four tables directly.
5. Verify pg_cron still executes `process_customer_care_followups()` and
   creates the expected CRM tasks. Production currently has an active
   five-minute job owned by `postgres`.
6. Inspect actual role/permission assignment and tenant membership schema.
   Design a separate tenant-scoped migration before any multi-tenant pilot.
7. Keep the Edge Function boundary separate. RLS does not constrain
   service-role requests.

No production database was modified by preparing this migration.

## Separate blocker — AI Edge Function service-role boundary

The current `supabase/functions/transmind-ai/index.ts` creates a Supabase
client with `SUPABASE_SERVICE_ROLE_KEY`. Its application-level request checks
validate the HTTP method, exact Origin, and required body fields, but the
handler does not call `auth.getUser()` or otherwise verify a user identity.
The website caller in `ai-companion-customer-care.js` sends only
`Content-Type: application/json` and a JSON body; it does not send an
Authorization bearer token or an API key.

Origin validation is a browser CORS control, not authentication. Read-only inspection of the production Supabase project on 2026-11-29
confirmed the deployed `transmind-ai` Edge Function is ACTIVE (version 12)
with `verify_jwt: false`. Its current deployed source uses
`SUPABASE_SERVICE_ROLE_KEY` and performs CRM/customer-care writes. The
deployed source hash (`0a42cd50…`) differs from the repository's current
`main` source blob (`b74c8156…`), and the live version does not contain
several customer-recovery/lead-scoring changes present in the repository.
This is deployment drift in addition to the missing gateway-JWT requirement.
The browser caller sends no user Authorization bearer token. This is a
confirmed security and release-readiness blocker; no exploit test or
unauthorized write was performed.

Before enabling lead capture or customer-care writes:
1. Change the implementation in a reviewed PR and validate it on an isolated
   Supabase staging project first. Do not simply toggle `verify_jwt` in
   production because the public browser chat currently sends no user session.
2. Split public read-only assistant behavior from privileged CRM/customer-care
   writes. Do not rely on Origin as authorization.
3. For privileged writes, validate the user with `auth.getUser(token)` and
   check a server-side permission plus tenant membership before using service
   role. Public lead capture must use a narrowly scoped, validated write path.
4. Remove unauthenticated lookups of customer memory by phone/name and avoid
   returning customer-identifying data to public sessions.
5. Add rate limits, payload limits, consent checks, audit logging, and tests.
6. Do not place the service-role key in browser code or return it to clients.

The RLS migration in this PR does not protect requests made with the
service-role key because service role bypasses RLS. This is why the Edge
Function boundary must be addressed independently.
